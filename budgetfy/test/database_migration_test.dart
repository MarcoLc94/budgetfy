import 'package:budgetfy/models/recurring_series.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Esquema tal como estaba en la versión 4 (la que tienen los teléfonos con
/// la app anterior instalada).
const _v4Schema = '''
  CREATE TABLE transactions(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    description TEXT NOT NULL,
    amount REAL NOT NULL,
    is_income INTEGER NOT NULL,
    date TEXT NOT NULL,
    category TEXT NOT NULL,
    is_recurring INTEGER NOT NULL DEFAULT 0,
    recurring_type TEXT NOT NULL DEFAULT 'monthly',
    recurring_interval INTEGER NOT NULL DEFAULT 7,
    recurring_group_id TEXT
  )
''';

late String dbPath;

Future<void> seedV4() async {
  final db = await databaseFactory.openDatabase(
    dbPath,
    options: OpenDatabaseOptions(
      version: 4,
      onCreate: (db, _) => db.execute(_v4Schema),
    ),
  );
  // Renta mensual creada en junio de 2020: jun..dic (7 filas).
  for (var m = 6; m <= 12; m++) {
    await db.insert('transactions', {
      'description': 'Renta',
      'amount': 5000.0,
      'is_income': 0,
      'date': DateTime(2020, m, 1).toIso8601String(),
      'category': 'Vivienda',
      'is_recurring': 1,
      'recurring_type': 'monthly',
      'recurring_interval': 7,
      'recurring_group_id': 'rg_renta',
    });
  }
  await db.insert('transactions', {
    'description': 'Súper',
    'amount': 800.0,
    'is_income': 0,
    'date': DateTime(2020, 3, 3).toIso8601String(),
    'category': 'Comida',
  });
  final future = DateTime.now().add(const Duration(days: 30));
  await db.insert('transactions', {
    'description': 'Tarjeta',
    'amount': 1200.0,
    'is_income': 0,
    'date': DateTime(future.year, future.month, future.day).toIso8601String(),
    'category': 'Servicios',
  });
  await db.close();
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUp(() async {
    await DatabaseService.closeForTest();
    dbPath = join(await getDatabasesPath(), 'budgetfy.db');
    await databaseFactory.deleteDatabase(dbPath);
    await seedV4();
  });

  tearDown(DatabaseService.closeForTest);

  test('migración v4 → v5 conserva todo y marca pagado/pendiente', () async {
    final y2020 = await DatabaseService.getByYear(2020);
    expect(y2020.length, 8);
    expect(y2020.every((t) => t.isPaid), isTrue);

    final future = await DatabaseService.getByRange(
        DateTime.now(), DateTime.now().add(const Duration(days: 60)));
    final tarjeta = future.singleWhere((t) => t.description == 'Tarjeta');
    expect(tarjeta.isPaid, isFalse);

    final series = await DatabaseService.getAllSeries();
    expect(series.length, 1);
    expect(series.single.id, 'rg_renta');
    expect(series.single.startDate, DateTime(2020, 6, 1));
    expect(series.single.endDate, isNull);
  });

  test('no duplica el año ya generado y extiende a años nuevos', () async {
    await DatabaseService.ensureRecurringForYear(2020);
    final renta2020 = (await DatabaseService.getByYear(2020))
        .where((t) => t.description == 'Renta');
    expect(renta2020.length, 7);

    await DatabaseService.ensureRecurringForYear(2021);
    await DatabaseService.ensureRecurringForYear(2021); // idempotente
    final renta2021 = (await DatabaseService.getByYear(2021))
        .where((t) => t.description == 'Renta')
        .toList();
    expect(renta2021.length, 12);
    expect(renta2021.every((t) => t.recurringGroupId == 'rg_renta'), isTrue);
  });

  test('una instancia borrada a mano no reaparece', () async {
    final rows = await DatabaseService.getByYear(2020);
    final julio = rows.singleWhere(
        (t) => t.description == 'Renta' && t.date.month == 7);
    await DatabaseService.deleteTransaction(julio.id!);
    await DatabaseService.ensureRecurringForYear(2020);
    final renta = (await DatabaseService.getByYear(2020))
        .where((t) => t.description == 'Renta');
    expect(renta.length, 6);
  });

  test('"este y los siguientes": editar y terminar la serie', () async {
    await DatabaseService.ensureRecurringForYear(2021);
    await DatabaseService.updateSeriesFrom(
      'rg_renta',
      DateTime(2021, 3, 1),
      description: 'Renta nueva',
      amount: 5500,
      isIncome: false,
      category: 'Vivienda',
    );
    final y2021 = await DatabaseService.getByYear(2021);
    expect(
        y2021.where((t) => t.amount == 5000 && t.date.month < 3).length, 2);
    expect(y2021.where((t) => t.amount == 5500).length, 10);

    await DatabaseService.endSeriesBefore('rg_renta', DateTime(2021, 6, 1));
    final after = await DatabaseService.getByYear(2021);
    expect(after.where((t) => t.recurringGroupId == 'rg_renta').length, 5);
    await DatabaseService.ensureRecurringForYear(2022);
    expect(await DatabaseService.getByYear(2022), isEmpty);
    final s = (await DatabaseService.getAllSeries()).single;
    expect(s.endDate, DateTime(2021, 5, 31));
    // La plantilla quedó con los valores nuevos.
    expect(s.amount, 5500);
  });

  test('respaldo: exportar y restaurar deja los mismos datos', () async {
    await DatabaseService.ensureRecurringForYear(2021);
    final backup = await DatabaseService.exportAll();
    final total = (backup['transactions'] as List).length;

    final rows = await DatabaseService.getByYear(2020);
    await DatabaseService.deleteTransactions(
        rows.map((t) => t.id!).toList());

    final n = await DatabaseService.importAll(backup);
    expect(n, total);
    expect((await DatabaseService.getByYear(2020)).length, 8);
    expect((await DatabaseService.getByYear(2021)).length, 12);
    // Tras restaurar no se regenera 2021 (ya estaba marcado).
    await DatabaseService.ensureRecurringForYear(2021);
    expect((await DatabaseService.getByYear(2021)).length, 12);
  });

  test('restaurar rechaza archivos que no son respaldo y no borra nada',
      () async {
    await expectLater(
      DatabaseService.importAll({'foo': 1}),
      throwsA(isA<FormatException>()),
    );
    expect((await DatabaseService.getByYear(2020)).length, 8);
  });

  test('instalación nueva: crear serie con fecha de fin', () async {
    await DatabaseService.closeForTest();
    await databaseFactory.deleteDatabase(dbPath);
    await DatabaseService.createSeries(RecurringSeries(
      id: 'rg_deuda',
      description: 'Deuda',
      amount: 1000,
      isIncome: false,
      category: 'Otro',
      type: RecurringType.monthly,
      intervalDays: 7,
      startDate: DateTime(2026, 11, 30),
      endDate: DateTime(2027, 4, 30),
    ));
    expect((await DatabaseService.getByYear(2026)).length, 2); // nov, dic
    await DatabaseService.ensureRecurringForYear(2027);
    expect((await DatabaseService.getByYear(2027)).length, 4); // ene..abr
  });
}
