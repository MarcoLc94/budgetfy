import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart' hide Transaction;
import '../models/concept.dart';
import '../models/payment_allocation.dart';
import '../models/recurring_series.dart';
import '../models/transaction.dart';
import '../sync/sync_schema.dart';
import 'pantry_service.dart';
import 'recurrence.dart';

class DatabaseService {
  static Database? _db;

  /// Versión del formato de respaldo (export/import).
  static const backupFormatVersion = 1;

  /// Cierra la conexión para que las pruebas abran una BD nueva.
  @visibleForTesting
  static Future<void> closeForTest() async {
    await _db?.close();
    _db = null;
  }

  static Future<Database> get _database async {
    _db ??= await _init();
    return _db!;
  }

  /// Conexión compartida (la usa también PantryService).
  static Future<Database> get database => _database;

  static const _createTransactions = '''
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
      recurring_group_id TEXT,
      is_paid INTEGER NOT NULL DEFAULT 1
    )
  ''';

  static const _createSeries = '''
    CREATE TABLE recurring_series(
      id TEXT PRIMARY KEY,
      description TEXT NOT NULL,
      amount REAL NOT NULL,
      is_income INTEGER NOT NULL,
      category TEXT NOT NULL,
      recurring_type TEXT NOT NULL,
      recurring_interval INTEGER NOT NULL DEFAULT 7,
      start_date TEXT NOT NULL,
      end_date TEXT,
      pay_offset INTEGER NOT NULL DEFAULT 0,
      adjust_weekend INTEGER NOT NULL DEFAULT 0
    )
  ''';

  /// Años ya generados por serie: así no se vuelven a crear instancias que
  /// el usuario borró a mano.
  static const _createGenerated = '''
    CREATE TABLE recurring_generated(
      series_id TEXT NOT NULL,
      year INTEGER NOT NULL,
      PRIMARY KEY(series_id, year)
    )
  ''';

  static const _createCategories = '''
    CREATE TABLE categories(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      is_income INTEGER NOT NULL,
      is_system INTEGER NOT NULL DEFAULT 0,
      hidden INTEGER NOT NULL DEFAULT 0,
      UNIQUE(name, is_income)
    )
  ''';

  /// Pagos con origen: qué ingreso pagó qué gasto. Los triggers mantienen la
  /// tabla limpia sin tocar cada ruta de borrado: si se borra un movimiento,
  /// o vuelve a quedar pendiente / por recibir, se quitan sus vínculos.
  static const _createAllocations = [
    '''
    CREATE TABLE IF NOT EXISTS payment_allocations(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      expense_tx_id INTEGER NOT NULL,
      income_tx_id INTEGER NOT NULL,
      amount REAL NOT NULL,
      created_at TEXT NOT NULL
    )
    ''',
    'CREATE INDEX IF NOT EXISTS alloc_expense ON payment_allocations(expense_tx_id)',
    'CREATE INDEX IF NOT EXISTS alloc_income ON payment_allocations(income_tx_id)',
    '''
    CREATE TRIGGER IF NOT EXISTS alloc_tx_deleted AFTER DELETE ON transactions
    BEGIN
      DELETE FROM payment_allocations
      WHERE expense_tx_id = old.id OR income_tx_id = old.id;
    END
    ''',
    '''
    CREATE TRIGGER IF NOT EXISTS alloc_tx_unpaid AFTER UPDATE OF is_paid ON transactions
    WHEN new.is_paid = 0
    BEGIN
      DELETE FROM payment_allocations
      WHERE expense_tx_id = new.id OR income_tx_id = new.id;
    END
    ''',
  ];

  static Future<void> _createAllocationTables(DatabaseExecutor db) async {
    for (final sql in _createAllocations) {
      await db.execute(sql);
    }
  }

  /// Nombre del archivo de la BD. Las pruebas usan uno distinto por archivo
  /// para poder correr en paralelo sin pisarse.
  @visibleForTesting
  static String fileName = 'budgetfy.db';

  static Future<Database> _init() async {
    final dbPath = join(await getDatabasesPath(), fileName);
    return openDatabase(
      dbPath,
      version: 12,
      onCreate: (db, _) async {
        await db.execute(_createTransactions);
        await db.execute(_createSeries);
        await db.execute(_createGenerated);
        await db.execute(_createCategories);
        await _seedCategories(db);
        await PantryService.createTables(db);
        await _createAllocationTables(db);
        await createSyncSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE transactions ADD COLUMN is_recurring INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (oldVersion < 3) {
          await db.execute(
            "ALTER TABLE transactions ADD COLUMN recurring_type TEXT NOT NULL DEFAULT 'monthly'",
          );
          await db.execute(
            'ALTER TABLE transactions ADD COLUMN recurring_interval INTEGER NOT NULL DEFAULT 7',
          );
        }
        if (oldVersion < 4) {
          await db.execute(
            'ALTER TABLE transactions ADD COLUMN recurring_group_id TEXT',
          );
          await _backfillRecurringGroups(db);
        }
        if (oldVersion < 5) {
          await _migrateToV5(db);
        }
        if (oldVersion < 6) {
          await _migrateToV6(db, createdInV5: oldVersion < 5);
        }
        if (oldVersion < 7) {
          await db.execute(_createCategories);
          await _seedCategories(db);
        }
        if (oldVersion < 8) {
          // Módulo Despensa: sus tablas (ya con el esquema actual) y el
          // concepto "Despensa".
          await PantryService.createTables(db);
          await _seedCategories(db);
        } else if (oldVersion < 9) {
          // Categorías, marcas y caducidad en la despensa.
          await PantryService.migrateToV9(db);
        }
        if (oldVersion >= 8 && oldVersion < 10) {
          // Despensas ligadas al monto de su fondo.
          await PantryService.migrateToV10(db);
        }
        if (oldVersion < 11) {
          // Pagos con origen (qué ingreso pagó qué deuda).
          await _createAllocationTables(db);
        }
        if (oldVersion < 12) {
          // Respaldo en la nube: sync_id por fila, cola y triggers.
          await createSyncSchema(db);
        }
      },
    );
  }

  /// Asigna un group id a los recurrentes existentes (creados antes de la
  /// versión 4), agrupándolos por sus campos comunes.
  static Future<void> _backfillRecurringGroups(Database db) async {
    final groups = await db.rawQuery('''
      SELECT DISTINCT description, amount, is_income, recurring_type, category
      FROM transactions WHERE is_recurring = 1
    ''');
    final batch = db.batch();
    var counter = 0;
    for (final g in groups) {
      final groupId = newRecurringGroupId(suffix: counter++);
      batch.update(
        'transactions',
        {'recurring_group_id': groupId},
        where:
            'is_recurring = 1 AND description = ? AND amount = ? '
            'AND is_income = ? AND recurring_type = ? AND category = ?',
        whereArgs: [
          g['description'],
          g['amount'],
          g['is_income'],
          g['recurring_type'],
          g['category'],
        ],
      );
    }
    await batch.commit(noResult: true);
  }

  /// v5: estado pagado/pendiente y series recurrentes con plantilla.
  /// - Lo de hoy o antes queda como pagado; lo futuro, pendiente.
  /// - Cada grupo recurrente existente se convierte en una serie sin fin,
  ///   marcando como generados los años que ya tienen instancias.
  static Future<void> _migrateToV5(Database db) async {
    await db.execute(
      'ALTER TABLE transactions ADD COLUMN is_paid INTEGER NOT NULL DEFAULT 1',
    );
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    await db.update(
      'transactions',
      {'is_paid': 0},
      where: 'date >= ?',
      whereArgs: [tomorrow.toIso8601String()],
    );

    await db.execute(_createSeries);
    await db.execute(_createGenerated);

    // MIN(date) hace que SQLite tome las demás columnas de esa misma fila.
    final groups = await db.rawQuery('''
      SELECT recurring_group_id AS id, description, amount, is_income,
             category, recurring_type, recurring_interval,
             MIN(date) AS start_date
      FROM transactions
      WHERE is_recurring = 1 AND recurring_group_id IS NOT NULL
      GROUP BY recurring_group_id
    ''');
    final batch = db.batch();
    for (final g in groups) {
      final start = DateTime.parse(g['start_date'] as String);
      batch.insert('recurring_series', {
        'id': g['id'],
        'description': g['description'],
        'amount': g['amount'],
        'is_income': g['is_income'],
        'category': g['category'],
        'recurring_type': g['recurring_type'],
        'recurring_interval': g['recurring_interval'],
        'start_date':
            DateTime(start.year, start.month, start.day).toIso8601String(),
        'end_date': null,
      });
    }
    await batch.commit(noResult: true);
    await db.execute('''
      INSERT OR IGNORE INTO recurring_generated(series_id, year)
      SELECT DISTINCT recurring_group_id, CAST(substr(date, 1, 4) AS INTEGER)
      FROM transactions
      WHERE is_recurring = 1 AND recurring_group_id IS NOT NULL
    ''');
  }

  /// v6: ajustes de día de pago en las series (anticipo y fin de semana).
  /// Las series existentes quedan sin ajustes. Si la tabla se acaba de crear
  /// en esta misma migración (desde < v5) ya trae las columnas.
  static Future<void> _migrateToV6(
    Database db, {
    required bool createdInV5,
  }) async {
    if (createdInV5) return;
    await db.execute(
      'ALTER TABLE recurring_series ADD COLUMN pay_offset INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute(
      'ALTER TABLE recurring_series ADD COLUMN adjust_weekend INTEGER NOT NULL DEFAULT 0',
    );
  }

  /// Conceptos predeterminados + los que ya usan los movimientos y series
  /// (p. ej. "General" o categorías de versiones anteriores).
  static Future<void> _seedCategories(DatabaseExecutor db) async {
    final batch = db.batch();
    for (final n in kDefaultIncomeCategories) {
      batch.insert(
        'categories',
        Concept(name: n, isIncome: true, isSystem: true).toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    for (final n in kDefaultExpenseCategories) {
      batch.insert(
        'categories',
        Concept(name: n, isIncome: false, isSystem: true).toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
    await _deriveCategoriesFromData(db);
  }

  static Future<void> _deriveCategoriesFromData(DatabaseExecutor db) async {
    for (final table in ['transactions', 'recurring_series']) {
      await db.execute('''
        INSERT OR IGNORE INTO categories(name, is_income, is_system, hidden)
        SELECT DISTINCT category, is_income, 0, 0 FROM $table
        WHERE category IS NOT NULL AND category != ''
      ''');
    }
  }

  static String newRecurringGroupId({int suffix = 0}) =>
      'rg_${DateTime.now().microsecondsSinceEpoch}_$suffix';

  static String _day(DateTime d) =>
      DateTime(d.year, d.month, d.day).toIso8601String();

  // ─── Transactions ──────────────────────────────────────────────────────────

  static Future<void> insertTransaction(Transaction t) async {
    final db = await _database;
    await db.insert('transactions', t.toMap());
  }

  static Future<void> updateTransaction(Transaction t) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.update(
        'transactions',
        t.toMap(),
        where: 'id = ?',
        whereArgs: [t.id],
      );
      await _trimAllocations(txn);
    });
  }

  // ─── Pagos con origen ──────────────────────────────────────────────────────

  static Future<List<Transaction>> getByIds(Iterable<int> ids) async {
    final list = ids.toList();
    if (list.isEmpty) return [];
    final db = await _database;
    final rows = await db.query(
      'transactions',
      where: 'id IN (${List.filled(list.length, '?').join(',')})',
      whereArgs: list,
    );
    return rows.map(Transaction.fromMap).toList();
  }

  static Future<List<PaymentAllocation>> getAllocations() async {
    final db = await _database;
    final rows = await db.query('payment_allocations', orderBy: 'id ASC');
    return rows.map(PaymentAllocation.fromMap).toList();
  }

  /// Ingresos ya recibidos con dinero libre, del más viejo al más reciente
  /// (lo primero que llegó es lo primero que se usa). Con
  /// [forExpense], lo que ese gasto ya tomaba cuenta como libre (se
  /// reemplaza al volver a elegir).
  static Future<List<IncomeSource>> incomeSources({int? forExpense}) async {
    final db = await _database;
    final rows = await db.rawQuery(
      '''
      SELECT t.id, t.description, t.date, t.amount,
             COALESCE(SUM(a.amount), 0) AS used
      FROM transactions t
      LEFT JOIN payment_allocations a
        ON a.income_tx_id = t.id AND a.expense_tx_id != ?
      WHERE t.is_income = 1 AND t.is_paid = 1
      GROUP BY t.id
      HAVING t.amount - used > 0.004
      ORDER BY t.date ASC, t.id ASC
    ''',
      [forExpense ?? -1],
    );
    return [
      for (final r in rows)
        IncomeSource(
          txId: r['id'] as int,
          description: r['description'] as String,
          date: DateTime.parse(r['date'] as String),
          amount: (r['amount'] as num).toDouble(),
          used: (r['used'] as num).toDouble(),
        ),
    ];
  }

  /// Registra con qué ingresos [sources] (id → monto) se pagó o abonó el
  /// gasto. Valida que cada ingreso esté recibido y tenga ese monto libre, y
  /// que no se cubra más que el gasto. Reemplaza los vínculos que tuviera.
  /// Si cubre el total, el gasto queda pagado; si cubre menos, es un abono
  /// y el gasto sigue pendiente por lo que falta (si ya estaba pagado, sigue
  /// pagado).
  static Future<void> payWith(int expenseId, Map<int, double> sources) async {
    final db = await _database;
    await db.transaction((txn) async {
      final exp = await txn.query(
        'transactions',
        where: 'id = ? AND is_income = 0',
        whereArgs: [expenseId],
      );
      if (exp.isEmpty) throw StateError('expense-not-found');
      await txn.delete(
        'payment_allocations',
        where: 'expense_tx_id = ?',
        whereArgs: [expenseId],
      );
      final total = sources.values.fold(0.0, (a, b) => a + b);
      if (total > (exp.first['amount'] as num).toDouble() + 0.004) {
        throw StateError('over-expense');
      }
      final now = DateTime.now().toIso8601String();
      for (final e in sources.entries) {
        if (e.value <= 0) continue;
        final r = await txn.rawQuery(
          '''
          SELECT t.amount - COALESCE((SELECT SUM(amount) FROM payment_allocations
                                      WHERE income_tx_id = t.id), 0) AS free
          FROM transactions t WHERE t.id = ? AND t.is_income = 1 AND t.is_paid = 1
        ''',
          [e.key],
        );
        if (r.isEmpty ||
            (r.first['free'] as num).toDouble() < e.value - 0.004) {
          throw StateError('income-not-available');
        }
        await txn.insert('payment_allocations', {
          'expense_tx_id': expenseId,
          'income_tx_id': e.key,
          'amount': e.value,
          'created_at': now,
        });
      }
      if ((exp.first['is_paid'] as int?) != 1 &&
          total >= (exp.first['amount'] as num).toDouble() - 0.004) {
        await txn.update(
          'transactions',
          {'is_paid': 1},
          where: 'id = ?',
          whereArgs: [expenseId],
        );
      }
    });
  }

  /// Si se bajó el monto de un gasto o de un ingreso, recorta sus vínculos
  /// (de los más recientes a los más viejos) para que nunca sumen más que el
  /// movimiento.
  static Future<void> _trimAllocations(DatabaseExecutor db) async {
    // Si un movimiento cambió de gasto a ingreso (o al revés), sus vínculos
    // ya no tienen sentido.
    await db.execute('''
      DELETE FROM payment_allocations
      WHERE expense_tx_id IN (SELECT id FROM transactions WHERE is_income = 1)
         OR income_tx_id IN (SELECT id FROM transactions WHERE is_income = 0)
    ''');
    for (final col in ['expense_tx_id', 'income_tx_id']) {
      final over = await db.rawQuery('''
        SELECT a.$col AS tx, t.amount AS amount, SUM(a.amount) AS used
        FROM payment_allocations a JOIN transactions t ON t.id = a.$col
        GROUP BY a.$col HAVING used > t.amount + 0.004
      ''');
      for (final o in over) {
        var excess =
            (o['used'] as num).toDouble() - (o['amount'] as num).toDouble();
        final allocs = await db.query(
          'payment_allocations',
          where: '$col = ?',
          whereArgs: [o['tx']],
          orderBy: 'id DESC',
        );
        for (final a in allocs) {
          if (excess <= 0.004) break;
          final amt = (a['amount'] as num).toDouble();
          if (amt <= excess) {
            await db.delete(
              'payment_allocations',
              where: 'id = ?',
              whereArgs: [a['id']],
            );
            excess -= amt;
          } else {
            await db.update(
              'payment_allocations',
              {'amount': amt - excess},
              where: 'id = ?',
              whereArgs: [a['id']],
            );
            excess = 0;
          }
        }
      }
    }
  }

  /// Marca pagado/pendiente la repetición de [seriesId] en el día [date].
  static Future<void> setSeriesPaidOn(
    String seriesId,
    DateTime date,
    bool paid,
  ) async {
    final db = await _database;
    final day = DateTime(date.year, date.month, date.day);
    await db.update(
      'transactions',
      {'is_paid': paid ? 1 : 0},
      where: 'recurring_group_id = ? AND date >= ? AND date < ?',
      whereArgs: [
        seriesId,
        day.toIso8601String(),
        DateTime(day.year, day.month, day.day + 1).toIso8601String(),
      ],
    );
  }

  static Future<void> setPaid(int id, bool paid) async {
    final db = await _database;
    await db.update(
      'transactions',
      {'is_paid': paid ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static Future<List<Transaction>> getByYear(int year) async {
    final db = await _database;
    final rows = await db.query(
      'transactions',
      where: 'date >= ? AND date < ?',
      whereArgs: [
        DateTime(year).toIso8601String(),
        DateTime(year + 1).toIso8601String(),
      ],
      orderBy: 'date DESC',
    );
    return rows.map(Transaction.fromMap).toList();
  }

  /// Movimientos entre [start] y [end] (ambos días incluidos), del más
  /// antiguo al más reciente. Puede cruzar de año.
  static Future<List<Transaction>> getByRange(
    DateTime start,
    DateTime end,
  ) async {
    final db = await _database;
    final to = DateTime(end.year, end.month, end.day + 1);
    final rows = await db.query(
      'transactions',
      where: 'date >= ? AND date < ?',
      whereArgs: [_day(start), to.toIso8601String()],
      orderBy: 'date ASC',
    );
    return rows.map(Transaction.fromMap).toList();
  }

  /// Ingresos menos egresos de todo lo registrado antes de [date]
  /// (lo que "traes" al iniciar un periodo). Con [paidOnly] solo cuenta lo
  /// ya recibido y pagado.
  static Future<double> balanceBefore(
    DateTime date, {
    bool paidOnly = false,
  }) async {
    final db = await _database;
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(CASE WHEN is_income = 1 THEN amount ELSE -amount END), 0) AS b '
      'FROM transactions WHERE date < ?${paidOnly ? ' AND is_paid = 1' : ''}',
      [_day(date)],
    );
    if (paidOnly) {
      // Los abonos a gastos aún pendientes también ya salieron.
      final ab = await db.rawQuery(
        '''SELECT COALESCE(SUM(a.amount), 0) AS s
           FROM payment_allocations a JOIN transactions t ON t.id = a.expense_tx_id
           WHERE t.is_paid = 0 AND t.date < ?''',
        [_day(date)],
      );
      return ((rows.first['b'] as num?)?.toDouble() ?? 0) -
          ((ab.first['s'] as num?)?.toDouble() ?? 0);
    }
    return (rows.first['b'] as num?)?.toDouble() ?? 0;
  }

  static Future<void> deleteTransaction(int id) async {
    final db = await _database;
    await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> deleteTransactions(List<int> ids) async {
    if (ids.isEmpty) return;
    final db = await _database;
    final placeholders = List.filled(ids.length, '?').join(',');
    await db.delete(
      'transactions',
      where: 'id IN ($placeholders)',
      whereArgs: ids,
    );
  }

  // ─── Recurring series ──────────────────────────────────────────────────────

  static Future<List<RecurringSeries>> getAllSeries() async {
    final db = await _database;
    final rows = await db.query('recurring_series');
    return rows.map(RecurringSeries.fromMap).toList();
  }

  /// Crea la serie y genera sus instancias del año en que empieza.
  static Future<void> createSeries(RecurringSeries s) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.insert('recurring_series', s.toMap());
      await _generateYear(txn, s, s.startDate.year);
    });
  }

  /// Genera las instancias de [year] de todas las series que aún no lo
  /// tengan. Es idempotente y segura de llamar varias veces.
  static Future<void> ensureRecurringForYear(int year) async {
    final db = await _database;
    await db.transaction((txn) async {
      final pending = await txn.rawQuery(
        '''
        SELECT s.* FROM recurring_series s
        WHERE NOT EXISTS (
          SELECT 1 FROM recurring_generated g
          WHERE g.series_id = s.id AND g.year = ?
        )
      ''',
        [year],
      );
      for (final row in pending) {
        await _generateYear(txn, RecurringSeries.fromMap(row), year);
      }
    });
  }

  static Future<void> ensureRecurringForRange(
    DateTime start,
    DateTime end,
  ) async {
    for (var y = start.year; y <= end.year; y++) {
      await ensureRecurringForYear(y);
    }
  }

  static Future<void> _generateYear(
    DatabaseExecutor txn,
    RecurringSeries s,
    int year,
  ) async {
    final dates = occurrencesBetween(
      s,
      DateTime(year, 1, 1),
      DateTime(year, 12, 31),
    );
    final batch = txn.batch();
    for (final d in dates) {
      batch.insert('transactions', s.instanceAt(d).toMap());
    }
    batch.insert('recurring_generated', {
      'series_id': s.id,
      'year': year,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    await batch.commit(noResult: true);
  }

  /// Cambia descripción/monto/tipo/categoría de la serie y de sus instancias
  /// desde [from] (incluido) en adelante.
  static Future<void> updateSeriesFrom(
    String seriesId,
    DateTime from, {
    required String description,
    required double amount,
    required bool isIncome,
    required String category,
  }) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.update(
        'recurring_series',
        {
          'description': description,
          'amount': amount,
          'is_income': isIncome ? 1 : 0,
          'category': category,
        },
        where: 'id = ?',
        whereArgs: [seriesId],
      );
      await txn.update(
        'transactions',
        {
          'description': description,
          'amount': amount,
          'is_income': isIncome ? 1 : 0,
          'category': category,
        },
        where: 'recurring_group_id = ? AND date >= ?',
        whereArgs: [seriesId, _day(from)],
      );
      await _trimAllocations(txn);
    });
  }

  /// Termina la serie el día anterior a [from] y borra sus instancias desde
  /// [from]. Si [from] es su primer día, elimina la serie completa.
  static Future<void> endSeriesBefore(String seriesId, DateTime from) async {
    final db = await _database;
    final rows = await db.query(
      'recurring_series',
      where: 'id = ?',
      whereArgs: [seriesId],
    );
    if (rows.isNotEmpty) {
      final s = RecurringSeries.fromMap(rows.first);
      if (!DateTime(from.year, from.month, from.day).isAfter(s.startDate)) {
        await deleteSeriesById(seriesId);
        return;
      }
    }
    final lastDay = DateTime(from.year, from.month, from.day - 1);
    await db.transaction((txn) async {
      await txn.update(
        'recurring_series',
        {'end_date': lastDay.toIso8601String()},
        where: 'id = ?',
        whereArgs: [seriesId],
      );
      await txn.delete(
        'transactions',
        where: 'recurring_group_id = ? AND date >= ?',
        whereArgs: [seriesId, _day(from)],
      );
    });
  }

  static Future<void> deleteSeriesById(String seriesId) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.delete(
        'transactions',
        where: 'recurring_group_id = ?',
        whereArgs: [seriesId],
      );
      await txn.delete(
        'recurring_series',
        where: 'id = ?',
        whereArgs: [seriesId],
      );
      await txn.delete(
        'recurring_generated',
        where: 'series_id = ?',
        whereArgs: [seriesId],
      );
    });
  }

  /// Elimina todas las instancias de una serie recurrente por su group id.
  /// El fallback por campos comunes cubre filas legadas sin group id.
  static Future<void> deleteRecurringSeries(Transaction t) async {
    if (t.recurringGroupId != null) {
      await deleteSeriesById(t.recurringGroupId!);
      return;
    }
    final db = await _database;
    await db.delete(
      'transactions',
      where:
          'is_recurring = 1 AND recurring_group_id IS NULL '
          'AND description = ? AND amount = ? '
          'AND is_income = ? AND recurring_type = ? AND category = ?',
      whereArgs: [
        t.description,
        t.amount,
        t.isIncome ? 1 : 0,
        t.recurringType.name,
        t.category,
      ],
    );
  }

  // ─── Categories ────────────────────────────────────────────────────────────

  static Future<List<Concept>> getCategories() async {
    final db = await _database;
    final rows = await db.query(
      'categories',
      orderBy: 'is_system DESC, name COLLATE NOCASE ASC',
    );
    return rows.map(Concept.fromMap).toList();
  }

  /// Crea un concepto; si ya existía (aunque estuviera oculto) lo reactiva.
  static Future<Concept> addCategory(String name, bool isIncome) async {
    final db = await _database;
    final clean = name.trim();
    final existing = await db.query(
      'categories',
      where: 'name = ? COLLATE NOCASE AND is_income = ?',
      whereArgs: [clean, isIncome ? 1 : 0],
    );
    if (existing.isNotEmpty) {
      final c = Concept.fromMap(existing.first);
      if (c.hidden) {
        await db.update(
          'categories',
          {'hidden': 0},
          where: 'id = ?',
          whereArgs: [c.id],
        );
      }
      return Concept(
        id: c.id,
        name: c.name,
        isIncome: c.isIncome,
        isSystem: c.isSystem,
      );
    }
    final id = await db.insert(
      'categories',
      Concept(name: clean, isIncome: isIncome).toMap(),
    );
    return Concept(id: id, name: clean, isIncome: isIncome);
  }

  /// Renombra un concepto y todos los movimientos/series que lo usan.
  static Future<void> renameCategory(Concept c, String newName) async {
    final db = await _database;
    final clean = newName.trim();
    final income = c.isIncome ? 1 : 0;
    await db.transaction((txn) async {
      await txn.update(
        'categories',
        {'name': clean},
        where: 'id = ?',
        whereArgs: [c.id],
      );
      for (final table in ['transactions', 'recurring_series']) {
        await txn.update(
          table,
          {'category': clean},
          where: 'category = ? AND is_income = ?',
          whereArgs: [c.name, income],
        );
      }
    });
  }

  static Future<void> setCategoryHidden(Concept c, bool hidden) async {
    final db = await _database;
    await db.update(
      'categories',
      {'hidden': hidden ? 1 : 0},
      where: 'id = ?',
      whereArgs: [c.id],
    );
  }

  /// Cuántos movimientos usan el concepto.
  static Future<int> categoryUsage(Concept c) async {
    final db = await _database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM transactions WHERE category = ? AND is_income = ?',
      [c.name, c.isIncome ? 1 : 0],
    );
    return (rows.first['n'] as int?) ?? 0;
  }

  // ─── Backup ────────────────────────────────────────────────────────────────

  /// Todo el contenido de la BD en un mapa serializable a JSON.
  static Future<Map<String, dynamic>> exportAll() async {
    final db = await _database;
    return {
      // Marca interna del formato: se conserva para que los respaldos
      // anteriores al cambio de nombre se sigan pudiendo importar.
      'app': 'budgetfy',
      'format': backupFormatVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'transactions': await db.query('transactions'),
      'recurring_series': await db.query('recurring_series'),
      'recurring_generated': await db.query('recurring_generated'),
      'categories': await db.query('categories'),
      for (final t in PantryService.tables) t: await db.query(t),
      'payment_allocations': await db.query('payment_allocations'),
    };
  }

  /// Reemplaza TODO el contenido por el del respaldo. Valida antes de borrar
  /// nada; si algo falla, la transacción se revierte y no se pierde nada.
  static Future<int> importAll(Map<String, dynamic> data) async {
    if (data['app'] != 'budgetfy' || data['transactions'] is! List) {
      throw const FormatException(
        'El archivo no es un respaldo de Mi presupuesto',
      );
    }
    final format = data['format'];
    if (format is! int || format > backupFormatVersion) {
      throw const FormatException(
        'El respaldo es de una versión más nueva de la app',
      );
    }
    List<Map<String, dynamic>> rows(String key) =>
        ((data[key] as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

    final txs = rows('transactions');
    final series = rows('recurring_series');
    final generated = rows('recurring_generated');
    final categories = rows('categories');
    // Validación: que cada fila se pueda leer con los modelos actuales.
    for (final t in txs) {
      Transaction.fromMap(t);
    }
    for (final s in series) {
      RecurringSeries.fromMap(s);
    }

    final db = await _database;
    await db.transaction((txn) async {
      await txn.delete('transactions');
      await txn.delete('recurring_series');
      await txn.delete('recurring_generated');
      await txn.delete('categories');
      for (final t in PantryService.tables) {
        await txn.delete(t);
      }
      await txn.delete('payment_allocations');
      final batch = txn.batch();
      for (final t in txs) {
        batch.insert('transactions', t);
      }
      for (final s in series) {
        batch.insert('recurring_series', s);
      }
      for (final g in generated) {
        batch.insert(
          'recurring_generated',
          g,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      for (final c in categories) {
        batch.insert(
          'categories',
          c,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      for (final r in rows('payment_allocations')) {
        batch.insert('payment_allocations', r);
      }
      // Respaldos anteriores a la despensa (o a sus categorías) no traen
      // estas tablas.
      for (final t in PantryService.tables) {
        for (final r in rows(t)) {
          batch.insert(t, r);
        }
      }
      await batch.commit(noResult: true);
      if (rows('pantry_categories').isEmpty) {
        await PantryService.seedDefaultCategories(txn);
      }
      // Respaldos anteriores no traen conceptos: predeterminados + los usados.
      if (categories.isEmpty) {
        await _seedCategories(txn);
      } else {
        await _deriveCategoriesFromData(txn);
      }
    });
    return txs.length;
  }
}
