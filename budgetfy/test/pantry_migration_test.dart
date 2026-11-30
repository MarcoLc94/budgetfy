import 'package:budgetfy/services/database_service.dart';
import 'package:budgetfy/services/pantry_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Tablas de la despensa como quedaron en la versión 8 (sin categorías,
/// marcas ni caducidad).
const _v8 = [
  '''CREATE TABLE pantry_products(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE COLLATE NOCASE,
    unit TEXT NOT NULL DEFAULT 'piece',
    price REAL NOT NULL DEFAULT 0,
    usual_qty REAL NOT NULL DEFAULT 1,
    is_basic INTEGER NOT NULL DEFAULT 0,
    cycle_days INTEGER NOT NULL DEFAULT 7,
    notes TEXT NOT NULL DEFAULT '')''',
  '''CREATE TABLE pantry_items(
    id INTEGER PRIMARY KEY AUTOINCREMENT, trip_id INTEGER NOT NULL,
    product_id INTEGER NOT NULL, planned_qty REAL NOT NULL, price REAL NOT NULL,
    price_is_real INTEGER NOT NULL DEFAULT 0, bought INTEGER NOT NULL DEFAULT 0,
    bought_qty REAL NOT NULL DEFAULT 0)''',
  '''CREATE TABLE transactions(
    id INTEGER PRIMARY KEY AUTOINCREMENT, description TEXT NOT NULL,
    amount REAL NOT NULL, is_income INTEGER NOT NULL, date TEXT NOT NULL,
    category TEXT NOT NULL, is_recurring INTEGER NOT NULL DEFAULT 0,
    recurring_type TEXT NOT NULL DEFAULT 'monthly',
    recurring_interval INTEGER NOT NULL DEFAULT 7, recurring_group_id TEXT,
    is_paid INTEGER NOT NULL DEFAULT 1)''',
  '''CREATE TABLE pantry_trips(
    id INTEGER PRIMARY KEY AUTOINCREMENT, fund_tx_id INTEGER NOT NULL,
    place_id INTEGER NOT NULL, budget REAL NOT NULL, date TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'created', total REAL NOT NULL DEFAULT 0,
    covered REAL NOT NULL DEFAULT 0, overage_tx_id INTEGER, closed_at TEXT)''',
  '''CREATE TABLE pantry_lots(
    id INTEGER PRIMARY KEY AUTOINCREMENT, product_id INTEGER NOT NULL,
    trip_id INTEGER, qty REAL NOT NULL, remaining REAL NOT NULL,
    unit_price REAL NOT NULL, bought_at TEXT NOT NULL, exhaust_on TEXT)''',
];

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  DatabaseService.fileName = 't_pantry_migration.db';

  test('v8 → v10: productos sin categoría ni marca; despensas que tomaron '
      'todo su fondo lo siguen', () async {
    await DatabaseService.closeForTest();
    final path = join(await getDatabasesPath(), DatabaseService.fileName);
    await databaseFactory.deleteDatabase(path);
    final old = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 8,
        onCreate: (db, _) async {
          for (final sql in _v8) {
            await db.execute(sql);
          }
          await db.insert('pantry_products', {'name': 'Huevo', 'price': 3});
          // Fondo de 1000: una despensa abierta lo tomó todo y otra parcial.
          await db.insert('transactions', {
            'description': 'Despensa',
            'amount': 1000,
            'is_income': 0,
            'date': DateTime(2026, 11, 15).toIso8601String(),
            'category': 'Despensa',
          });
          for (final b in [1000.0, 400.0]) {
            await db.insert('pantry_trips', {
              'fund_tx_id': 1,
              'place_id': 1,
              'budget': b,
              'date': DateTime(2026, 11, 15).toIso8601String(),
            });
          }
          await db.insert('pantry_lots', {
            'product_id': 1,
            'qty': 30,
            'remaining': 30,
            'unit_price': 3,
            'bought_at': DateTime(2026, 11, 20).toIso8601String(),
          });
        },
      ),
    );
    await old.close();

    final products = await PantryService.getProducts();
    expect(products.single.name, 'Huevo');
    expect(products.single.categoryId, isNull);
    expect(products.single.brandId, isNull);
    expect((await PantryService.getLots()).single.expiresOn, isNull);
    final cats = await PantryService.getCategories();
    expect(cats.map((c) => c.name), contains('Lácteos'));
    expect(cats.firstWhere((c) => c.name == 'Lácteos').perishable, isTrue);
    expect(await PantryService.getBrands(), isEmpty);
    final trips = await PantryService.getTrips();
    expect(
      {for (final t in trips) t.budget: t.followsFund},
      {1000.0: true, 400.0: false},
    );
    await DatabaseService.closeForTest();
  });
}
