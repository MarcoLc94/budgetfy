import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../services/database_service.dart';
import 'sync_schema.dart';

/// Un cambio de un registro, como lo intercambia el servidor.
class SyncChange {
  final String entity;
  final String id;
  final Map<String, dynamic>? data;
  final bool deleted;
  final String updatedAt;
  final String? spaceId;
  final int seq;

  const SyncChange({
    required this.entity,
    required this.id,
    required this.data,
    required this.deleted,
    required this.updatedAt,
    this.spaceId,
    this.seq = 0,
  });

  factory SyncChange.fromJson(Map<String, dynamic> j) => SyncChange(
    entity: j['entity'] as String,
    id: j['id'] as String,
    data:
        j['data'] is Map ? Map<String, dynamic>.from(j['data'] as Map) : null,
    deleted: j['deleted'] == true,
    updatedAt: j['updated_at'] as String,
    spaceId: j['space_id'] as String?,
    seq: (j['seq'] as num?)?.toInt() ?? 0,
  );

  Map<String, dynamic> toJson(String spaceId) => {
    'space_id': spaceId,
    'entity': entity,
    'id': id,
    if (!deleted && data != null) 'data': data,
    'deleted': deleted,
    'updated_at': updatedAt,
  };
}

/// Lado local de la sincronización (la BD de la app).
class SyncStore {
  static Future<Database> get _db => DatabaseService.database;

  // ─── Estado ───────────────────────────────────────────────────────────────

  static Future<void> setEnabled(bool on) async {
    final db = await _db;
    await db.update('sync_flags', {'enabled': on ? 1 : 0}, where: 'id = 1');
  }

  static Future<int> pendingCount() async {
    final db = await _db;
    final r = await db.rawQuery('SELECT COUNT(*) AS n FROM sync_outbox');
    return (r.first['n'] as int?) ?? 0;
  }

  /// ¿Hay datos capturados por el usuario? (los catálogos iniciales no
  /// cuentan).
  static Future<bool> hasUserData() async {
    final db = await _db;
    for (final t in ['transactions', 'pantry_products', 'pantry_trips']) {
      final r = await db.rawQuery('SELECT 1 FROM $t LIMIT 1');
      if (r.isNotEmpty) return true;
    }
    return false;
  }

  /// Anota todas las filas actuales para subirlas (primera vinculación o al
  /// combinar con lo que ya hay en la nube).
  static Future<void> enqueueAll() async {
    final db = await _db;
    await db.transaction((txn) async {
      for (final t in syncTables) {
        await txn.execute('''
          INSERT OR REPLACE INTO sync_outbox(entity, sync_id, deleted, updated_at)
          SELECT '${t.name}', sync_id, 0, $nowSql FROM ${t.name}
          WHERE sync_id IS NOT NULL
        ''');
      }
    });
  }

  /// Borra todo lo local sincronizable sin anotarlo (para reemplazarlo con
  /// lo de la nube).
  static Future<void> wipeSyncedData() async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.update('sync_flags', {'applying': 1}, where: 'id = 1');
      for (final t in syncTables.reversed) {
        await txn.delete(t.name);
      }
      await txn.delete('sync_alias');
      await txn.delete('sync_inbox');
      await txn.update('sync_flags', {'applying': 0}, where: 'id = 1');
    });
  }

  /// Al cerrar sesión: deja de anotar y olvida el estado con el servidor.
  /// Los datos locales se quedan.
  static Future<void> reset() async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.update('sync_flags', {
        'enabled': 0,
        'applying': 0,
      }, where: 'id = 1');
      await txn.delete('sync_outbox');
      await txn.delete('sync_inbox');
      await txn.delete('sync_alias');
      await txn.delete('sync_cursors');
    });
  }

  static Future<Map<String, int>> cursors() async {
    final db = await _db;
    return {
      for (final r in await db.query('sync_cursors'))
        r['space_id'] as String: r['seq'] as int,
    };
  }

  static Future<void> saveCursors(Map<String, int> cursors) async {
    final db = await _db;
    final batch = db.batch();
    cursors.forEach((space, seq) {
      batch.insert('sync_cursors', {
        'space_id': space,
        'seq': seq,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    await batch.commit(noResult: true);
  }

  // ─── Subir ────────────────────────────────────────────────────────────────

  /// Siguientes cambios a subir, con sus datos actuales y las referencias
  /// traducidas a sync_id.
  static Future<List<SyncChange>> outbox({int limit = 500}) async {
    final db = await _db;
    final rows = await db.query(
      'sync_outbox',
      orderBy: 'updated_at',
      limit: limit,
    );
    final out = <SyncChange>[];
    final refCache = <String, String?>{};
    for (final r in rows) {
      final entity = r['entity'] as String;
      final id = r['sync_id'] as String;
      final t = syncTableByName[entity];
      if (t == null) continue;
      var deleted = r['deleted'] == 1;
      Map<String, dynamic>? data;
      if (!deleted) {
        final found = await db.query(
          entity,
          where: 'sync_id = ?',
          whereArgs: [id],
        );
        if (found.isEmpty) {
          // Se borró sin que el trigger lo anotara: se manda como borrado.
          deleted = true;
        } else {
          data = await _toRemote(db, t, found.first, refCache);
        }
      }
      out.add(
        SyncChange(
          entity: entity,
          id: id,
          data: data,
          deleted: deleted,
          updatedAt: r['updated_at'] as String,
        ),
      );
    }
    return out;
  }

  /// Quita de la cola lo que el servidor ya recibió, salvo que haya vuelto a
  /// cambiar mientras se subía.
  static Future<void> acknowledge(List<SyncChange> sent) async {
    final db = await _db;
    final batch = db.batch();
    for (final c in sent) {
      batch.delete(
        'sync_outbox',
        where: 'entity = ? AND sync_id = ? AND updated_at = ?',
        whereArgs: [c.entity, c.id, c.updatedAt],
      );
    }
    await batch.commit(noResult: true);
  }

  static Future<Map<String, dynamic>> _toRemote(
    DatabaseExecutor db,
    SyncTable t,
    Map<String, Object?> row,
    Map<String, String?> cache,
  ) async {
    final data = Map<String, dynamic>.from(row)..remove('sync_id');
    if (t.localId) data.remove('id');
    for (final e in t.fks.entries) {
      final v = data[e.key];
      if (v is! int || v == 0) {
        data[e.key] = null;
        continue;
      }
      final key = '${e.value}:$v';
      if (!cache.containsKey(key)) {
        final r = await db.query(
          e.value,
          columns: ['sync_id'],
          where: 'id = ?',
          whereArgs: [v],
        );
        cache[key] = r.isEmpty ? null : r.first['sync_id'] as String?;
      }
      data[e.key] = cache[key];
    }
    return data;
  }

  // ─── Bajar ────────────────────────────────────────────────────────────────

  /// Aplica cambios del servidor (más los que esperaban una referencia).
  /// Devuelve si cambió algo local.
  static Future<bool> apply(List<SyncChange> incoming) async {
    final db = await _db;
    var changed = false;
    await db.transaction((txn) async {
      await txn.update('sync_flags', {'applying': 1}, where: 'id = 1');
      final waiting = [
        for (final r in await txn.query('sync_inbox'))
          SyncChange(
            entity: r['entity'] as String,
            id: r['sync_id'] as String,
            data:
                r['data'] == null
                    ? null
                    : Map<String, dynamic>.from(
                      jsonDecode(r['data'] as String) as Map,
                    ),
            deleted: r['deleted'] == 1,
            updatedAt: r['updated_at'] as String,
          ),
      ];
      await txn.delete('sync_inbox');
      // Lo más nuevo por registro, en orden de dependencias.
      final latest = <String, SyncChange>{};
      for (final c in [...waiting, ...incoming]) {
        if (!syncTableByName.containsKey(c.entity)) continue;
        latest['${c.entity}/${c.id}'] = c;
      }
      final order = {
        for (var i = 0; i < syncTables.length; i++) syncTables[i].name: i,
      };
      var pending =
          latest.values.toList()
            ..sort((a, b) => order[a.entity]!.compareTo(order[b.entity]!));
      final columns = <String, Set<String>>{};
      // Repetir mientras haya avances: una fila puede esperar a otra que
      // viene más adelante en el mismo lote.
      while (pending.isNotEmpty) {
        final next = <SyncChange>[];
        for (final c in pending) {
          final r = await _applyOne(txn, c, columns);
          if (r == null) {
            next.add(c);
          } else if (r) {
            changed = true;
          }
        }
        if (next.length == pending.length) {
          for (final c in next) {
            await txn.insert('sync_inbox', {
              'entity': c.entity,
              'sync_id': c.id,
              'data': c.data == null ? null : jsonEncode(c.data),
              'deleted': c.deleted ? 1 : 0,
              'updated_at': c.updatedAt,
            }, conflictAlgorithm: ConflictAlgorithm.replace);
          }
          break;
        }
        pending = next;
      }
      await txn.update('sync_flags', {'applying': 0}, where: 'id = 1');
    });
    return changed;
  }

  /// true: aplicado; false: no hacía falta; null: falta una referencia.
  static Future<bool?> _applyOne(
    Transaction txn,
    SyncChange c,
    Map<String, Set<String>> columns,
  ) async {
    final t = syncTableByName[c.entity]!;
    final localId = await _localSyncId(txn, t.name, c.id);

    // Un cambio local más reciente que aún no se sube gana.
    if (localId != null) {
      final mine = await txn.query(
        'sync_outbox',
        columns: ['updated_at'],
        where: 'entity = ? AND sync_id = ?',
        whereArgs: [t.name, localId],
      );
      if (mine.isNotEmpty &&
          _after(mine.first['updated_at'] as String, c.updatedAt)) {
        return false;
      }
    }

    if (c.deleted) {
      if (localId == null) return false;
      await txn.delete(t.name, where: 'sync_id = ?', whereArgs: [localId]);
      await txn.delete(
        'sync_alias',
        where: 'entity = ? AND sync_id = ?',
        whereArgs: [t.name, localId],
      );
      return true;
    }

    final cols = columns[t.name] ??= {
      for (final r in await txn.rawQuery('PRAGMA table_info(${t.name})'))
        r['name'] as String,
    };
    final values = <String, Object?>{};
    for (final e in (c.data ?? const <String, dynamic>{}).entries) {
      if (!cols.contains(e.key) || e.key == 'sync_id') continue;
      if (t.localId && e.key == 'id') continue;
      values[e.key] = e.value is bool ? ((e.value as bool) ? 1 : 0) : e.value;
    }
    for (final e in t.fks.entries) {
      if (!values.containsKey(e.key)) continue;
      final ref = values[e.key];
      if (ref == null) {
        values[e.key] = t.requiredFks.contains(e.key) ? 0 : null;
        continue;
      }
      final target = await _localSyncId(txn, e.value, ref as String);
      if (target == null) return null;
      final row = await txn.query(
        e.value,
        columns: ['id'],
        where: 'sync_id = ?',
        whereArgs: [target],
      );
      values[e.key] = row.first['id'];
    }

    try {
      if (localId != null) {
        if (values.isEmpty) return false;
        await txn.update(
          t.name,
          values,
          where: 'sync_id = ?',
          whereArgs: [localId],
        );
        return true;
      }
      // ¿La misma fila creada en este teléfono con otro id?
      if (t.naturalKey.isNotEmpty &&
          t.naturalKey.every((k) => values[k] != null)) {
        final same = await txn.query(
          t.name,
          columns: ['sync_id'],
          where: t.naturalKey.map((k) => '$k = ?').join(' AND '),
          whereArgs: [for (final k in t.naturalKey) values[k]],
          limit: 1,
        );
        if (same.isNotEmpty) {
          final mineId = same.first['sync_id'] as String;
          await txn.insert('sync_alias', {
            'entity': t.name,
            'alias_id': c.id,
            'sync_id': mineId,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
          await txn.update(
            t.name,
            values,
            where: 'sync_id = ?',
            whereArgs: [mineId],
          );
          return true;
        }
      }
      await txn.insert(t.name, {...values, 'sync_id': c.id});
      return true;
    } on DatabaseException catch (e) {
      debugPrint('sync: no se aplicó ${t.name}/${c.id}: $e');
      return false;
    }
  }

  /// sync_id local de un registro remoto (directo o por alias).
  static Future<String?> _localSyncId(
    DatabaseExecutor db,
    String table,
    String id,
  ) async {
    final direct = await db.query(
      table,
      columns: ['sync_id'],
      where: 'sync_id = ?',
      whereArgs: [id],
    );
    if (direct.isNotEmpty) return id;
    final alias = await db.query(
      'sync_alias',
      columns: ['sync_id'],
      where: 'entity = ? AND alias_id = ?',
      whereArgs: [table, id],
    );
    return alias.isEmpty ? null : alias.first['sync_id'] as String;
  }

  static bool _after(String a, String b) {
    final da = DateTime.tryParse(a), db = DateTime.tryParse(b);
    if (da == null || db == null) return a.compareTo(b) > 0;
    return da.isAfter(db);
  }
}
