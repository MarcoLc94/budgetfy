import 'package:sqflite/sqflite.dart';

/// Una tabla que se respalda en la nube.
///
/// Cada fila lleva un `sync_id` (UUID) que la identifica en todos los
/// teléfonos; los ids enteros siguen siendo locales. Las columnas que apuntan
/// a otra tabla ([fks]) viajan como el `sync_id` de la fila apuntada.
class SyncTable {
  final String name;

  /// columna → tabla a la que apunta.
  final Map<String, String> fks;

  /// Columnas de [fks] que no admiten nulo (sin destino se guardan como 0,
  /// igual que una referencia rota en local).
  final Set<String> requiredFks;

  /// Columnas que identifican la fila aunque tenga otro `sync_id` (mismo
  /// concepto creado en dos teléfonos): en vez de duplicarla se enlaza.
  final List<String> naturalKey;

  /// ¿`id` es entero local (autoincremental)? Si no, viaja con los datos.
  final bool localId;

  const SyncTable(
    this.name, {
    this.fks = const {},
    this.requiredFks = const {},
    this.naturalKey = const [],
    this.localId = true,
  });
}

/// En orden de dependencias: primero lo que otras tablas apuntan.
const syncTables = [
  SyncTable('categories', naturalKey: ['name', 'is_income']),
  SyncTable('recurring_series', naturalKey: ['id'], localId: false),
  SyncTable(
    'recurring_generated',
    naturalKey: ['series_id', 'year'],
    localId: false,
  ),
  SyncTable('transactions'),
  SyncTable(
    'payment_allocations',
    fks: {'expense_tx_id': 'transactions', 'income_tx_id': 'transactions'},
    requiredFks: {'expense_tx_id', 'income_tx_id'},
  ),
  SyncTable('pantry_categories', naturalKey: ['name']),
  SyncTable('pantry_brands', naturalKey: ['name']),
  SyncTable('pantry_places', naturalKey: ['name']),
  SyncTable(
    'pantry_products',
    fks: {'category_id': 'pantry_categories', 'brand_id': 'pantry_brands'},
    naturalKey: ['name'],
  ),
  SyncTable(
    'pantry_trips',
    fks: {
      'fund_tx_id': 'transactions',
      'place_id': 'pantry_places',
      'overage_tx_id': 'transactions',
    },
    requiredFks: {'fund_tx_id', 'place_id'},
  ),
  SyncTable(
    'pantry_items',
    fks: {'trip_id': 'pantry_trips', 'product_id': 'pantry_products'},
    requiredFks: {'trip_id', 'product_id'},
  ),
  SyncTable(
    'pantry_lots',
    fks: {'product_id': 'pantry_products', 'trip_id': 'pantry_trips'},
    requiredFks: {'product_id'},
  ),
  SyncTable(
    'pantry_moves',
    fks: {'product_id': 'pantry_products'},
    requiredFks: {'product_id'},
  ),
];

final syncTableByName = {for (final t in syncTables) t.name: t};

/// UUID v4 generado por SQLite (se evalúa por fila).
const uuidSql =
    "lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || "
    "substr(lower(hex(randomblob(2))), 2) || '-' || "
    "substr('89ab', 1 + (abs(random()) % 4), 1) || "
    "substr(lower(hex(randomblob(2))), 2) || '-' || lower(hex(randomblob(6)))";

/// Hora actual en el formato que espera el servidor (RFC 3339, UTC).
const nowSql = "strftime('%Y-%m-%dT%H:%M:%fZ', 'now')";

/// Solo se anotan cambios con la cuenta vinculada y si no los está
/// aplicando la propia sincronización (para no devolverlos al servidor).
const _active =
    '(SELECT enabled = 1 AND applying = 0 FROM sync_flags WHERE id = 1)';

/// v12: `sync_id` en cada tabla, cola de cambios y triggers que la llenan.
/// Los triggers evitan tocar cada ruta de escritura de la app.
Future<void> createSyncSchema(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS sync_flags(
      id INTEGER PRIMARY KEY CHECK (id = 1),
      enabled INTEGER NOT NULL DEFAULT 0,
      applying INTEGER NOT NULL DEFAULT 0
    )
  ''');
  await db.execute(
    'INSERT OR IGNORE INTO sync_flags(id, enabled, applying) VALUES (1, 0, 0)',
  );
  // Último cambio local pendiente de subir por registro.
  await db.execute('''
    CREATE TABLE IF NOT EXISTS sync_outbox(
      entity TEXT NOT NULL,
      sync_id TEXT NOT NULL,
      deleted INTEGER NOT NULL,
      updated_at TEXT NOT NULL,
      PRIMARY KEY(entity, sync_id)
    )
  ''');
  // Cambios recibidos que apuntan a algo que aún no llega.
  await db.execute('''
    CREATE TABLE IF NOT EXISTS sync_inbox(
      entity TEXT NOT NULL,
      sync_id TEXT NOT NULL,
      data TEXT,
      deleted INTEGER NOT NULL,
      updated_at TEXT NOT NULL,
      PRIMARY KEY(entity, sync_id)
    )
  ''');
  // Otro teléfono creó la misma fila (mismo concepto, mismo producto) con
  // otro sync_id: ese id remoto apunta a la fila local.
  await db.execute('''
    CREATE TABLE IF NOT EXISTS sync_alias(
      entity TEXT NOT NULL,
      alias_id TEXT NOT NULL,
      sync_id TEXT NOT NULL,
      PRIMARY KEY(entity, alias_id)
    )
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS sync_cursors(
      space_id TEXT PRIMARY KEY,
      seq INTEGER NOT NULL
    )
  ''');

  for (final t in syncTables) {
    final cols = await db.rawQuery('PRAGMA table_info(${t.name})');
    if (cols.isEmpty) continue; // BD parcial (solo pasa en pruebas antiguas)
    if (!cols.any((c) => c['name'] == 'sync_id')) {
      await db.execute('ALTER TABLE ${t.name} ADD COLUMN sync_id TEXT');
    }
    await db.execute(
      'UPDATE ${t.name} SET sync_id = $uuidSql WHERE sync_id IS NULL',
    );
    await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS ${t.name}_sync_id '
      'ON ${t.name}(sync_id)',
    );
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS ${t.name}_sync_ins AFTER INSERT ON ${t.name}
      BEGIN
        UPDATE ${t.name} SET sync_id = $uuidSql
        WHERE rowid = new.rowid AND sync_id IS NULL;
        INSERT OR REPLACE INTO sync_outbox(entity, sync_id, deleted, updated_at)
        SELECT '${t.name}', sync_id, 0, $nowSql FROM ${t.name}
        WHERE rowid = new.rowid AND $_active;
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS ${t.name}_sync_upd AFTER UPDATE ON ${t.name}
      WHEN new.sync_id IS NOT NULL AND $_active
      BEGIN
        INSERT OR REPLACE INTO sync_outbox(entity, sync_id, deleted, updated_at)
        VALUES ('${t.name}', new.sync_id, 0, $nowSql);
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS ${t.name}_sync_del AFTER DELETE ON ${t.name}
      WHEN old.sync_id IS NOT NULL AND $_active
      BEGIN
        INSERT OR REPLACE INTO sync_outbox(entity, sync_id, deleted, updated_at)
        VALUES ('${t.name}', old.sync_id, 1, $nowSql);
      END
    ''');
  }
}
