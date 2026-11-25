import 'package:budgetfy/models/concept.dart';
import 'package:budgetfy/models/recurring_series.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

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
  DatabaseService.fileName = 't_migration.db';

  setUp(() async {
    await DatabaseService.closeForTest();
    dbPath = join(await getDatabasesPath(), DatabaseService.fileName);
    await databaseFactory.deleteDatabase(dbPath);
    await seedV4();
  });

  tearDown(DatabaseService.closeForTest);

  test('migración v4 → v5 conserva todo y marca pagado/pendiente', () async {
    final y2020 = await DatabaseService.getByYear(2020);
    expect(y2020.length, 8);
    expect(y2020.every((t) => t.isPaid), isTrue);

    final future = await DatabaseService.getByRange(
      DateTime.now(),
      DateTime.now().add(const Duration(days: 60)),
    );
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
    final renta2020 = (await DatabaseService.getByYear(
      2020,
    )).where((t) => t.description == 'Renta');
    expect(renta2020.length, 7);

    await DatabaseService.ensureRecurringForYear(2021);
    await DatabaseService.ensureRecurringForYear(2021); // idempotente
    final renta2021 =
        (await DatabaseService.getByYear(
          2021,
        )).where((t) => t.description == 'Renta').toList();
    expect(renta2021.length, 12);
    expect(renta2021.every((t) => t.recurringGroupId == 'rg_renta'), isTrue);
  });

  test('una instancia borrada a mano no reaparece', () async {
    final rows = await DatabaseService.getByYear(2020);
    final julio = rows.singleWhere(
      (t) => t.description == 'Renta' && t.date.month == 7,
    );
    await DatabaseService.deleteTransaction(julio.id!);
    await DatabaseService.ensureRecurringForYear(2020);
    final renta = (await DatabaseService.getByYear(
      2020,
    )).where((t) => t.description == 'Renta');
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
    expect(y2021.where((t) => t.amount == 5000 && t.date.month < 3).length, 2);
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
    await DatabaseService.deleteTransactions(rows.map((t) => t.id!).toList());

    final n = await DatabaseService.importAll(backup);
    expect(n, total);
    expect((await DatabaseService.getByYear(2020)).length, 8);
    expect((await DatabaseService.getByYear(2021)).length, 12);
    // Tras restaurar no se regenera 2021 (ya estaba marcado).
    await DatabaseService.ensureRecurringForYear(2021);
    expect((await DatabaseService.getByYear(2021)).length, 12);
  });

  test(
    'restaurar rechaza archivos que no son respaldo y no borra nada',
    () async {
      await expectLater(
        DatabaseService.importAll({'foo': 1}),
        throwsA(isA<FormatException>()),
      );
      expect((await DatabaseService.getByYear(2020)).length, 8);
    },
  );

  test('instalación nueva: crear serie con fecha de fin', () async {
    await DatabaseService.closeForTest();
    await databaseFactory.deleteDatabase(dbPath);
    await DatabaseService.createSeries(
      RecurringSeries(
        id: 'rg_deuda',
        description: 'Deuda',
        amount: 1000,
        isIncome: false,
        category: 'Otro',
        type: RecurringType.monthly,
        intervalDays: 7,
        startDate: DateTime(2026, 11, 30),
        endDate: DateTime(2027, 4, 30),
      ),
    );
    expect((await DatabaseService.getByYear(2026)).length, 2); // nov, dic
    await DatabaseService.ensureRecurringForYear(2027);
    expect((await DatabaseService.getByYear(2027)).length, 4); // ene..abr
  });

  test('migración v5 → v6: series existentes quedan sin ajustes', () async {
    await DatabaseService.closeForTest();
    await databaseFactory.deleteDatabase(dbPath);
    final db = await databaseFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 5,
        onCreate: (db, _) async {
          await db.execute(_v4Schema);
          await db.execute(
            'ALTER TABLE transactions ADD COLUMN is_paid INTEGER NOT NULL DEFAULT 1',
          );
          await db.execute('''
              CREATE TABLE recurring_series(id TEXT PRIMARY KEY,
                description TEXT NOT NULL, amount REAL NOT NULL,
                is_income INTEGER NOT NULL, category TEXT NOT NULL,
                recurring_type TEXT NOT NULL,
                recurring_interval INTEGER NOT NULL DEFAULT 7,
                start_date TEXT NOT NULL, end_date TEXT)''');
          await db.execute('''
              CREATE TABLE recurring_generated(series_id TEXT NOT NULL,
                year INTEGER NOT NULL, PRIMARY KEY(series_id, year))''');
          await db.insert('recurring_series', {
            'id': 'rg_v5',
            'description': 'Sueldo',
            'amount': 9000.0,
            'is_income': 1,
            'category': 'Salario',
            'recurring_type': 'monthly',
            'start_date': DateTime(2027, 1, 1).toIso8601String(),
          });
        },
      ),
    );
    await db.close();

    final s = (await DatabaseService.getAllSeries()).single;
    expect(s.payOffsetDays, 0);
    expect(s.adjustWeekend, isFalse);
    // Sin ajustes: el sábado 1 de enero de 2028 sigue siendo ese día.
    await DatabaseService.ensureRecurringForYear(2028);
    final y2028 = await DatabaseService.getByYear(2028);
    expect(y2028.any((t) => t.date == DateTime(2028, 1, 1)), isTrue);
  });

  test('editar reglas: "cada 15 días" desde 30 nov pasa a quincenal', () async {
    await DatabaseService.closeForTest();
    await databaseFactory.deleteDatabase(dbPath);
    final finance = FinanceProvider();
    await finance.add(
      Transaction(
        description: 'Sueldo',
        amount: 8000,
        isIncome: true,
        date: DateTime(2026, 11, 30),
        category: 'Salario',
        isRecurring: true,
        recurringType: RecurringType.custom,
        recurringIntervalDays: 15,
      ),
    );
    await finance.loadYear(2026);
    final dec =
        finance.transactions
            .where((t) => t.date.year == 2026 && t.date.month == 12)
            .map((t) => t.date.day)
            .toList()
          ..sort();
    expect(dec, [15, 30]); // el comportamiento que reportó el usuario

    final first = finance.transactions.singleWhere(
      (t) => t.date == DateTime(2026, 11, 30),
    );
    await finance.replaceSeriesFrom(
      first,
      first.copyWith(recurringType: RecurringType.fortnight),
      adjustWeekend: true,
    );

    expect((await DatabaseService.getAllSeries()).length, 1);
    final y2026 =
        (await DatabaseService.getByYear(2026)).map((t) => t.date).toList()
          ..sort();
    expect(y2026, [
      DateTime(2026, 11, 30),
      DateTime(2026, 12, 15),
      DateTime(2026, 12, 31),
    ]);
    await DatabaseService.ensureRecurringForYear(2027);
    final jan =
        (await DatabaseService.getByYear(
            2027,
          )).where((t) => t.date.month == 1).map((t) => t.date.day).toList()
          ..sort();
    expect(jan, [15, 29]); // 31 ene 2027 es domingo -> viernes 29
  });

  group('conceptos', () {
    test('migración: predeterminados + los que ya se usan (General)', () async {
      // seedV4 crea movimientos con "Vivienda", "Comida", "Servicios".
      await DatabaseService.getByYear(2020); // abre y migra a v7
      final all = await DatabaseService.getCategories();
      bool has(String n, bool inc) =>
          all.any((c) => c.name == n && c.isIncome == inc);
      expect(has('Préstamo', true), isTrue);
      expect(has('Pensión', true), isTrue);
      expect(has('Ahorro', false), isTrue);
      expect(has('Vivienda', false), isTrue);
    });

    test(
      'migración rescata conceptos usados que no son predeterminados',
      () async {
        await DatabaseService.closeForTest();
        await databaseFactory.deleteDatabase(dbPath);
        final db = await databaseFactory.openDatabase(
          dbPath,
          options: OpenDatabaseOptions(
            version: 4,
            onCreate: (db, _) => db.execute(_v4Schema),
          ),
        );
        await db.insert('transactions', {
          'description': 'x',
          'amount': 1.0,
          'is_income': 0,
          'date': DateTime(2020, 1, 1).toIso8601String(),
          'category': 'General',
        });
        await db.insert('transactions', {
          'description': 'y',
          'amount': 1.0,
          'is_income': 1,
          'date': DateTime(2020, 1, 2).toIso8601String(),
          'category': 'Aguinaldo',
        });
        await db.close();
        final all = await DatabaseService.getCategories();
        expect(
          all.any((c) => c.name == 'General' && !c.isIncome && !c.isSystem),
          isTrue,
        );
        expect(all.any((c) => c.name == 'Aguinaldo' && c.isIncome), isTrue);
      },
    );

    test('crear, evitar duplicados y reactivar ocultos', () async {
      final a = await DatabaseService.addCategory('Gimnasio', false);
      final b = await DatabaseService.addCategory('gimnasio ', false);
      expect(b.id, a.id); // mismo concepto (sin importar mayúsculas)
      await DatabaseService.setCategoryHidden(a, true);
      final c = await DatabaseService.addCategory('Gimnasio', false);
      expect(c.id, a.id);
      final g = (await DatabaseService.getCategories()).singleWhere(
        (x) => x.name == 'Gimnasio',
      );
      expect(g.hidden, isFalse);
      // El mismo nombre como ingreso es otro concepto.
      final inc = await DatabaseService.addCategory('Gimnasio', true);
      expect(inc.id, isNot(a.id));
    });

    test('renombrar actualiza movimientos y series que lo usan', () async {
      final c = await DatabaseService.addCategory('Gym', false);
      await DatabaseService.insertTransaction(
        Transaction(
          description: 'Mensualidad',
          amount: 500,
          isIncome: false,
          date: DateTime(2020, 4, 1),
          category: 'Gym',
        ),
      );
      await DatabaseService.createSeries(
        RecurringSeries(
          id: 'rg_gym',
          description: 'Gym',
          amount: 500,
          isIncome: false,
          category: 'Gym',
          type: RecurringType.monthly,
          intervalDays: 7,
          startDate: DateTime(2021, 1, 1),
        ),
      );
      await DatabaseService.renameCategory(c, 'Gimnasio');
      final y2020 = await DatabaseService.getByYear(2020);
      expect(y2020.any((t) => t.category == 'Gym'), isFalse);
      expect(y2020.any((t) => t.category == 'Gimnasio'), isTrue);
      expect(
        (await DatabaseService.getByYear(
          2021,
        )).every((t) => t.category == 'Gimnasio'),
        isTrue,
      );
      final s = (await DatabaseService.getAllSeries()).singleWhere(
        (x) => x.id == 'rg_gym',
      );
      expect(s.category, 'Gimnasio');
      expect(
        await DatabaseService.categoryUsage(
          Concept(id: c.id, name: 'Gimnasio', isIncome: false),
        ),
        13,
      );
    });

    test('restaurar un respaldo viejo (sin conceptos) los regenera', () async {
      await DatabaseService.addCategory('Gimnasio', false);
      final backup =
          await DatabaseService.exportAll()
            ..remove('categories');
      await DatabaseService.importAll(backup);
      final all = await DatabaseService.getCategories();
      expect(all.any((c) => c.name == 'Pensión'), isTrue);
      expect(all.any((c) => c.name == 'Vivienda'), isTrue);
    });
  });

  test('editar: un movimiento único se vuelve recurrente', () async {
    await DatabaseService.closeForTest();
    await databaseFactory.deleteDatabase(dbPath);
    final finance = FinanceProvider();
    await finance.add(
      Transaction(
        description: 'Renta',
        amount: 4000,
        isIncome: false,
        date: DateTime(2026, 11, 5),
        category: 'Vivienda',
        isPaid: true,
      ),
    );
    await finance.loadYear(2026);
    final single = finance.transactions.single;
    expect(single.isRecurring, isFalse);

    await finance.convertToRecurring(
      single,
      single.copyWith(isRecurring: true, recurringType: RecurringType.monthly),
    );

    final y2026 = (await DatabaseService.getByYear(2026))
      ..sort((a, b) => a.date.compareTo(b.date));
    expect(y2026.map((t) => t.date), [
      DateTime(2026, 11, 5),
      DateTime(2026, 12, 5),
    ]); // el original ya no existe aparte: no hay duplicado el 5 de nov
    expect(y2026.every((t) => t.isRecurring), isTrue);
    expect(y2026.first.isPaid, isTrue); // conserva "pagado"
    expect((await DatabaseService.getAllSeries()).length, 1);
  });
}
