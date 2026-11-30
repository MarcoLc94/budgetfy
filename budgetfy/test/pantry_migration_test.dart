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
  '''CREATE TABLE pantry_lots(
    id INTEGER PRIMARY KEY AUTOINCREMENT, product_id INTEGER NOT NULL,
    trip_id INTEGER, qty REAL NOT NULL, remaining REAL NOT NULL,
    unit_price REAL NOT NULL, bought_at TEXT NOT NULL, exhaust_on TEXT)''',
];

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  DatabaseService.fileName = 't_pantry_migration.db';

  test('v8 → v9: productos existentes quedan sin categoría ni marca', () async {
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
    await DatabaseService.closeForTest();
  });
}
