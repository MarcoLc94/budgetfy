import 'dart:convert';

import 'package:budgetfy/services/database_service.dart';
import 'package:budgetfy/sync/cloud_api.dart';
import 'package:budgetfy/sync/cloud_provider.dart';
import 'package:budgetfy/sync/sync_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MemoryVault implements TokenVault {
  String? token;
  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String? t) async => token = t;
}

/// Servidor mínimo en memoria con las mismas reglas que el backend:
/// último en escribir gana y un seq global.
class FakeServer {
  static const space = '11111111-1111-4111-8111-111111111111';
  final records = <String, Map<String, dynamic>>{};
  var seq = 0;
  var username = '';
  var refreshCount = 0;

  late final client = MockClient((req) async {
    final body =
        req.body.isEmpty ? <String, dynamic>{} : jsonDecode(req.body) as Map;
    Map<String, dynamic> session() => {
      'access_token': 'a${++refreshCount}',
      'access_expires_at': DateTime.now()
          .toUtc()
          .add(const Duration(minutes: 15))
          .toIso8601String(),
      'refresh_token': 'r$refreshCount',
      'user': {
        'id': '22222222-2222-4222-8222-222222222222',
        'email': 'yo@example.com',
        'name': 'Yo',
        'username': username,
        'personal_space_id': space,
      },
    };
    http.Response json(Object o, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(o)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

    switch (req.url.path) {
      case '/v1/auth/google':
      case '/v1/auth/refresh':
        return json(session());
      case '/v1/auth/logout':
        return http.Response('', 204);
      case '/v1/me/username':
        final u = (body['username'] as String).toLowerCase();
        if (u == 'tomado') return json({'error': 'ese @usuario ya existe'}, 409);
        username = u;
        return json({'username': u});
      case '/v1/sync/push':
        final results = [];
        for (final c in body['changes'] as List) {
          final key = '${c['entity']}/${c['id']}';
          final old = records[key];
          if (old != null &&
              !DateTime.parse(
                c['updated_at'] as String,
              ).isAfter(DateTime.parse(old['updated_at'] as String))) {
            results.add({'id': c['id'], 'status': 'stale'});
            continue;
          }
          records[key] = {...(c as Map<String, dynamic>), 'seq': ++seq};
          results.add({'id': c['id'], 'status': 'ok', 'seq': seq});
        }
        return json({'results': results});
      case '/v1/sync/pull':
        final from = ((body['cursors'] as Map)[space] as num?)?.toInt() ?? 0;
        final limit = (body['limit'] as num).toInt();
        final all =
            records.values.where((r) => (r['seq'] as int) > from).toList()
              ..sort((a, b) => (a['seq'] as int).compareTo(b['seq'] as int));
        final page = all.take(limit).toList();
        return json({
          'spaces': [],
          'changes': page,
          'cursors': {space: page.isEmpty ? from : page.last['seq']},
          'has_more': all.length > limit,
        });
      case '/v1/events':
        return http.Response('', 200);
    }
    return json({'error': 'no encontrado'}, 404);
  });

  CloudProvider phone(MemoryVault vault) => CloudProvider(
    vault: vault,
    signIn: () async => 'id-token',
    apiFactory: (onRotated, refresh) => CloudApi(
      onRefreshRotated: onRotated,
      refreshToken: refresh,
      client: client,
      base: 'https://fake',
    ),
  );
}

Future<void> openPhone(String name) async {
  await DatabaseService.closeForTest();
  DatabaseService.fileName = 't_cloud_$name.db';
}

Future<void> wipePhone(String name) async {
  await openPhone(name);
  await databaseFactory.deleteDatabase(
    join(await getDatabasesPath(), DatabaseService.fileName),
  );
}

Future<int> count(String table, [String where = '1']) async {
  final db = await DatabaseService.database;
  final r = await db.rawQuery('SELECT COUNT(*) AS n FROM $table WHERE $where');
  return r.first['n'] as int;
}

Future<void> addExpense(String d, double amount) async {
  final db = await DatabaseService.database;
  await db.insert('transactions', {
    'description': d,
    'amount': amount,
    'is_income': 0,
    'date': '2026-12-05T00:00:00.000',
    'category': 'Otros',
    'is_paid': 1,
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await wipePhone('a');
    await wipePhone('b');
  });
  tearDown(DatabaseService.closeForTest);

  test('vincular sube todo; otro teléfono vacío baja todo', () async {
    final server = FakeServer();
    await openPhone('a');
    await addExpense('Renta', 5000);
    await addExpense('Luz', 400);
    final a = server.phone(MemoryVault());
    await a.load();
    expect(
      await a.link(choose: () async => fail('no debe preguntar')),
      isTrue,
    );
    expect(a.linked, isTrue);
    expect(await SyncStore.pendingCount(), 0);
    expect(
      server.records.keys.where((k) => k.startsWith('transactions/')),
      hasLength(2),
    );

    // Teléfono B: nuevo, sin datos propios → toma los de la nube sin preguntar.
    await openPhone('b');
    SharedPreferences.setMockInitialValues({});
    final b = server.phone(MemoryVault());
    await b.load();
    var reloaded = false;
    b.onRemoteChanges = () async => reloaded = true;
    expect(await b.link(choose: () async => fail('no debe preguntar')), isTrue);
    expect(reloaded, isTrue);
    expect(await count('transactions'), 2);
    expect(await count('transactions', "description = 'Renta'"), 1);
    // Catálogos sin duplicar.
    final concepts = await count('categories');
    await openPhone('a');
    expect(await count('categories'), concepts);
  });

  test('cambios en un teléfono llegan al otro (alta, edición y borrado)', () async {
    final server = FakeServer();
    await openPhone('a');
    await addExpense('Renta', 5000);
    final a = server.phone(MemoryVault());
    await a.load();
    await a.link(choose: () async => null);

    await openPhone('b');
    SharedPreferences.setMockInitialValues({});
    final b = server.phone(MemoryVault());
    await b.load();
    await b.link(choose: () async => null);

    // B edita y agrega.
    final db = await DatabaseService.database;
    await db.update(
      'transactions',
      {'amount': 5200.0},
      where: "description = 'Renta'",
    );
    await addExpense('Internet', 600);
    await b.syncNow();
    expect(await SyncStore.pendingCount(), 0);

    // A recibe.
    await openPhone('a');
    await a.syncNow();
    expect(await count('transactions'), 2);
    expect(
      await count('transactions', "description = 'Renta' AND amount = 5200"),
      1,
    );

    // A borra; B lo recibe.
    final dbA = await DatabaseService.database;
    await dbA.delete('transactions', where: "description = 'Internet'");
    await a.syncNow();
    await openPhone('b');
    await b.syncNow();
    expect(await count('transactions', "description = 'Internet'"), 0);
    expect(await count('transactions'), 1);
  });

  test('si ambos tienen datos pregunta: usar la nube reemplaza; cancelar no '
      'vincula', () async {
    final server = FakeServer();
    await openPhone('a');
    await addExpense('Renta', 5000);
    final a = server.phone(MemoryVault());
    await a.load();
    await a.link(choose: () async => null);

    await openPhone('b');
    SharedPreferences.setMockInitialValues({});
    await addExpense('Gasto de B', 50);
    final vault = MemoryVault();
    final b = server.phone(vault);
    await b.load();
    var asked = 0;
    expect(
      await b.link(
        choose: () async {
          asked++;
          return null;
        },
      ),
      isFalse,
    );
    expect(asked, 1);
    expect(b.linked, isFalse);
    expect(vault.token, isNull);
    expect(await count('transactions'), 1);

    expect(await b.link(choose: () async => LinkChoice.useCloud), isTrue);
    expect(await count('transactions', "description = 'Gasto de B'"), 0);
    expect(await count('transactions', "description = 'Renta'"), 1);
  });

  test('combinar conserva ambos', () async {
    final server = FakeServer();
    await openPhone('a');
    await addExpense('Renta', 5000);
    final a = server.phone(MemoryVault());
    await a.load();
    await a.link(choose: () async => null);

    await openPhone('b');
    SharedPreferences.setMockInitialValues({});
    await addExpense('Gasto de B', 50);
    final b = server.phone(MemoryVault());
    await b.load();
    await b.link(choose: () async => LinkChoice.combine);
    expect(await count('transactions'), 2);

    await openPhone('a');
    await a.syncNow();
    expect(await count('transactions'), 2);
  });

  test('sesión guardada se recupera al abrir; cerrar sesión deja los datos',
      () async {
    final server = FakeServer();
    await openPhone('a');
    await addExpense('Renta', 5000);
    final vault = MemoryVault();
    final a = server.phone(vault);
    await a.load();
    await a.link(choose: () async => null);
    expect(await a.setUsername('tomado'), 'ese @usuario ya existe');
    expect(await a.setUsername('Marco.Dev'), isNull);
    expect(a.user!.username, 'marco.dev');

    final again = server.phone(vault);
    await again.load();
    expect(again.linked, isTrue);
    expect(again.user!.username, 'marco.dev');

    await again.logout();
    expect(again.linked, isFalse);
    expect(vault.token, isNull);
    expect(await count('transactions'), 1);
    // Ya sin cuenta, los cambios no se anotan.
    await addExpense('Otro', 1);
    expect(await SyncStore.pendingCount(), 0);
    a.dispose();
    again.dispose();
  });
}
