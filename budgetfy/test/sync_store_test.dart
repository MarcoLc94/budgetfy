import 'package:budgetfy/services/database_service.dart';
import 'package:budgetfy/sync/sync_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> reset() async {
  await DatabaseService.closeForTest();
  await databaseFactory.deleteDatabase(
    join(await getDatabasesPath(), DatabaseService.fileName),
  );
}

Future<Database> get db => DatabaseService.database;

/// Datos de un "teléfono A": un fondo, una tienda, un producto con
/// categoría y una despensa con un renglón.
Future<void> seedPhoneA() async {
  final d = await db;
  final fund = await d.insert('transactions', {
    'description': 'Súper',
    'amount': 1500.0,
    'is_income': 0,
    'date': '2026-12-01T00:00:00.000',
    'category': 'Despensa',
    'is_paid': 1,
  });
  final income = await d.insert('transactions', {
    'description': 'Quincena',
    'amount': 8000.0,
    'is_income': 1,
    'date': '2026-11-30T00:00:00.000',
    'category': 'Salario',
    'is_paid': 1,
  });
  await d.insert('payment_allocations', {
    'expense_tx_id': fund,
    'income_tx_id': income,
    'amount': 1500.0,
    'created_at': '2026-12-01T00:00:00.000',
  });
  final cat =
      (await d.query(
            'pantry_categories',
            where: 'name = ?',
            whereArgs: ['Lácteos'],
          )).first['id']
          as int;
  final place = await d.insert('pantry_places', {'name': 'Soriana'});
  final product = await d.insert('pantry_products', {
    'name': 'Leche',
    'price': 28.0,
    'category_id': cat,
  });
  final trip = await d.insert('pantry_trips', {
    'fund_tx_id': fund,
    'place_id': place,
    'budget': 1500.0,
    'date': '2026-12-01T00:00:00.000',
  });
  await d.insert('pantry_items', {
    'trip_id': trip,
    'product_id': product,
    'planned_qty': 2.0,
    'price': 28.0,
  });
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  DatabaseService.fileName = 't_sync_store.db';

  setUp(reset);
  tearDown(DatabaseService.closeForTest);

  test('cada fila recibe sync_id y sin cuenta no se anota nada', () async {
    await seedPhoneA();
    final d = await db;
    final nulls = await d.rawQuery(
      'SELECT COUNT(*) AS n FROM pantry_products WHERE sync_id IS NULL',
    );
    expect(nulls.first['n'], 0);
    final cats = await d.rawQuery(
      'SELECT COUNT(*) AS n FROM categories WHERE sync_id IS NULL',
    );
    expect(cats.first['n'], 0);
    expect(await SyncStore.pendingCount(), 0);
  });

  test('con cuenta: alta, cambio y borrado quedan en la cola', () async {
    await SyncStore.setEnabled(true);
    final d = await db;
    final id = await d.insert('pantry_places', {'name': 'Walmart'});
    var out = await SyncStore.outbox();
    expect(out, hasLength(1));
    expect(out.single.entity, 'pantry_places');
    expect(out.single.data!['name'], 'Walmart');
    expect(out.single.data!.containsKey('id'), isFalse);

    await d.update(
      'pantry_places',
      {'name': 'Walmart Centro'},
      where: 'id = ?',
      whereArgs: [id],
    );
    out = await SyncStore.outbox();
    expect(out.single.data!['name'], 'Walmart Centro');

    await d.delete('pantry_places', where: 'id = ?', whereArgs: [id]);
    out = await SyncStore.outbox();
    expect(out.single.deleted, isTrue);
    expect(out.single.data, isNull);

    await SyncStore.acknowledge(out);
    expect(await SyncStore.pendingCount(), 0);
  });

  test('otro teléfono recibe todo con referencias y sin duplicar '
      'catálogos', () async {
    await seedPhoneA();
    await SyncStore.enqueueAll();
    final fromA = await SyncStore.outbox(limit: 1000);
    final trip = fromA.firstWhere((c) => c.entity == 'pantry_trips');
    expect(trip.data!['fund_tx_id'], isA<String>());
    expect(trip.data!['overage_tx_id'], isNull);

    // Teléfono B: instalación nueva (con sus catálogos iniciales propios).
    await reset();
    await SyncStore.setEnabled(true);
    final catsBefore = (await (await db).query('pantry_categories')).length;
    final conceptsBefore = (await (await db).query('categories')).length;

    expect(await SyncStore.apply(fromA), isTrue);
    final d = await db;
    // Lo aplicado no vuelve a subir.
    expect(await SyncStore.pendingCount(), 0);
    expect((await d.query('pantry_categories')).length, catsBefore);
    expect((await d.query('categories')).length, conceptsBefore);

    final rows = await d.rawQuery('''
      SELECT p.name AS product, c.name AS category, pl.name AS place,
             t.description AS fund, i.planned_qty AS qty
      FROM pantry_items i
      JOIN pantry_trips tr ON tr.id = i.trip_id
      JOIN pantry_products p ON p.id = i.product_id
      JOIN pantry_categories c ON c.id = p.category_id
      JOIN pantry_places pl ON pl.id = tr.place_id
      JOIN transactions t ON t.id = tr.fund_tx_id
    ''');
    expect(rows, hasLength(1));
    expect(rows.single['product'], 'Leche');
    expect(rows.single['category'], 'Lácteos');
    expect(rows.single['place'], 'Soriana');
    expect(rows.single['fund'], 'Súper');
    expect(rows.single['qty'], 2.0);

    final alloc = await d.rawQuery('''
      SELECT e.description AS expense, i.description AS income
      FROM payment_allocations a
      JOIN transactions e ON e.id = a.expense_tx_id
      JOIN transactions i ON i.id = a.income_tx_id
    ''');
    expect(alloc.single['expense'], 'Súper');
    expect(alloc.single['income'], 'Quincena');

    // Una categoría enlazada: los cambios con el id del otro teléfono
    // llegan a la fila local.
    final lacteosA = fromA.firstWhere(
      (c) => c.entity == 'pantry_categories' && c.data!['name'] == 'Lácteos',
    );
    await SyncStore.apply([
      SyncChange(
        entity: 'pantry_categories',
        id: lacteosA.id,
        data: {...lacteosA.data!, 'shelf_life_days': 12},
        deleted: false,
        updatedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    ]);
    final lacteos = await d.query(
      'pantry_categories',
      where: 'name = ?',
      whereArgs: ['Lácteos'],
    );
    expect(lacteos.single['shelf_life_days'], 12);
  });

  test('un renglón que llega antes que su despensa espera y luego se '
      'aplica', () async {
    await seedPhoneA();
    await SyncStore.enqueueAll();
    final fromA = await SyncStore.outbox(limit: 1000);
    await reset();
    await SyncStore.setEnabled(true);

    final items = fromA.where((c) => c.entity == 'pantry_items').toList();
    final rest = fromA.where((c) => c.entity != 'pantry_items').toList();
    await SyncStore.apply(items);
    expect(await (await db).query('pantry_items'), isEmpty);
    await SyncStore.apply(rest);
    expect(await (await db).query('pantry_items'), hasLength(1));
  });

  test('borrado remoto quita la fila; un cambio local más nuevo gana', () async {
    await SyncStore.setEnabled(true);
    final d = await db;
    final id = await d.insert('pantry_places', {'name': 'Chedraui'});
    final syncId =
        (await d.query('pantry_places', where: 'id = ?', whereArgs: [id]))
                .first['sync_id']
            as String;

    // El cambio local (pendiente) es más nuevo que el remoto: se conserva.
    await SyncStore.apply([
      SyncChange(
        entity: 'pantry_places',
        id: syncId,
        data: {'name': 'Viejo'},
        deleted: false,
        updatedAt: '2020-01-01T00:00:00Z',
      ),
    ]);
    expect(
      (await d.query('pantry_places', where: 'id = ?', whereArgs: [id]))
          .first['name'],
      'Chedraui',
    );

    await SyncStore.acknowledge(await SyncStore.outbox());
    await SyncStore.apply([
      SyncChange(
        entity: 'pantry_places',
        id: syncId,
        data: null,
        deleted: true,
        updatedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    ]);
    expect(
      await d.query('pantry_places', where: 'id = ?', whereArgs: [id]),
      isEmpty,
    );
    expect(await SyncStore.pendingCount(), 0);
  });
}
