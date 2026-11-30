import 'package:sqflite/sqflite.dart' hide Transaction;
import '../models/pantry.dart';
import '../models/transaction.dart';
import 'database_service.dart';

/// Acceso a datos del módulo Despensa (misma BD que los movimientos).
class PantryService {
  /// Tablas del módulo, en el orden en que se respaldan.
  static const tables = [
    'pantry_categories',
    'pantry_brands',
    'pantry_places',
    'pantry_products',
    'pantry_trips',
    'pantry_items',
    'pantry_lots',
    'pantry_moves',
  ];

  static Future<void> createTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pantry_places(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pantry_products(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE,
        unit TEXT NOT NULL DEFAULT 'piece',
        price REAL NOT NULL DEFAULT 0,
        usual_qty REAL NOT NULL DEFAULT 1,
        is_basic INTEGER NOT NULL DEFAULT 0,
        cycle_days INTEGER NOT NULL DEFAULT 7,
        notes TEXT NOT NULL DEFAULT '',
        category_id INTEGER,
        brand_id INTEGER
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pantry_trips(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        fund_tx_id INTEGER NOT NULL,
        place_id INTEGER NOT NULL,
        budget REAL NOT NULL,
        date TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'created',
        total REAL NOT NULL DEFAULT 0,
        covered REAL NOT NULL DEFAULT 0,
        overage_tx_id INTEGER,
        closed_at TEXT,
        follows_fund INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pantry_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        trip_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        planned_qty REAL NOT NULL,
        price REAL NOT NULL,
        price_is_real INTEGER NOT NULL DEFAULT 0,
        bought INTEGER NOT NULL DEFAULT 0,
        bought_qty REAL NOT NULL DEFAULT 0,
        expires_on TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pantry_lots(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        trip_id INTEGER,
        qty REAL NOT NULL,
        remaining REAL NOT NULL,
        unit_price REAL NOT NULL,
        bought_at TEXT NOT NULL,
        exhaust_on TEXT,
        expires_on TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pantry_moves(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        kind TEXT NOT NULL,
        qty REAL NOT NULL,
        value REAL NOT NULL,
        date TEXT NOT NULL
      )
    ''');
    await _createCatalogs(db);
  }

  static const _createCategories = '''
    CREATE TABLE IF NOT EXISTS pantry_categories(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE COLLATE NOCASE,
      perishable INTEGER NOT NULL DEFAULT 0,
      shelf_life_days INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    )
  ''';

  static const _createBrands = '''
    CREATE TABLE IF NOT EXISTS pantry_brands(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE COLLATE NOCASE,
      created_at TEXT NOT NULL
    )
  ''';

  /// Categorías iniciales (se pueden editar o borrar). Las perecederas
  /// traen una vida típica para sugerir la caducidad.
  static const _defaultCategories = [
    ('Proteínas', true, 4),
    ('Lácteos', true, 10),
    ('Verduras', true, 7),
    ('Frutas', true, 7),
    ('Legumbres', false, 0),
    ('Cereales', false, 0),
    ('Aceites y grasas', false, 0),
    ('Limpieza', false, 0),
    ('Otros', false, 0),
  ];

  static Future<void> _createCatalogs(DatabaseExecutor db) async {
    await db.execute(_createCategories);
    await db.execute(_createBrands);
    await seedDefaultCategories(db);
  }

  /// Inserta las categorías iniciales que falten.
  static Future<void> seedDefaultCategories(DatabaseExecutor db) async {
    final now = DateTime.now().toIso8601String();
    for (final (name, perishable, days) in _defaultCategories) {
      await db.insert('pantry_categories', {
        'name': name,
        'perishable': perishable ? 1 : 0,
        'shelf_life_days': days,
        'created_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  /// v10: las despensas abiertas que tomaron todo su fondo pasan a seguirlo.
  static Future<void> migrateToV10(DatabaseExecutor db) async {
    await db.execute(
      'ALTER TABLE pantry_trips ADD COLUMN follows_fund INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute('''
      UPDATE pantry_trips SET follows_fund = 1
      WHERE status != 'closed' AND budget >= (
        SELECT t.amount FROM transactions t WHERE t.id = pantry_trips.fund_tx_id
      ) - 0.005
    ''');
  }

  /// v9: categorías, marcas y caducidad. Los productos existentes quedan sin
  /// categoría y sin marca.
  static Future<void> migrateToV9(DatabaseExecutor db) async {
    await db.execute(
      'ALTER TABLE pantry_products ADD COLUMN category_id INTEGER',
    );
    await db.execute('ALTER TABLE pantry_products ADD COLUMN brand_id INTEGER');
    await db.execute('ALTER TABLE pantry_items ADD COLUMN expires_on TEXT');
    await db.execute('ALTER TABLE pantry_lots ADD COLUMN expires_on TEXT');
    await _createCatalogs(db);
  }

  static Future<Database> get _db => DatabaseService.database;

  static String _day(DateTime d) =>
      DateTime(d.year, d.month, d.day).toIso8601String();

  // ─── Lugares ───────────────────────────────────────────────────────────────

  static Future<List<PantryPlace>> getPlaces() async {
    final db = await _db;
    final rows = await db.query(
      'pantry_places',
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(PantryPlace.fromMap).toList();
  }

  /// Devuelve el lugar con ese nombre (sin importar mayúsculas) o lo crea.
  static Future<PantryPlace> placeNamed(String name) async {
    final db = await _db;
    final clean = name.trim();
    final found = await db.query(
      'pantry_places',
      where: 'name = ? COLLATE NOCASE',
      whereArgs: [clean],
    );
    if (found.isNotEmpty) return PantryPlace.fromMap(found.first);
    final id = await db.insert('pantry_places', {'name': clean});
    return PantryPlace(id: id, name: clean);
  }

  // ─── Categorías y marcas ───────────────────────────────────────────────────

  static Future<List<PantryCategory>> getCategories() async {
    final db = await _db;
    final rows = await db.query(
      'pantry_categories',
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(PantryCategory.fromMap).toList();
  }

  /// Devuelve la categoría con ese nombre o la crea (solo con el nombre).
  static Future<PantryCategory> categoryNamed(String name) async {
    final db = await _db;
    final clean = name.trim();
    final found = await db.query(
      'pantry_categories',
      where: 'name = ? COLLATE NOCASE',
      whereArgs: [clean],
    );
    if (found.isNotEmpty) return PantryCategory.fromMap(found.first);
    final c = PantryCategory(name: clean, createdAt: DateTime.now());
    final id = await db.insert('pantry_categories', c.toMap());
    return PantryCategory.fromMap({...c.toMap(), 'id': id});
  }

  /// Guarda cambios de una categoría existente. [StateError] si el nombre ya
  /// lo tiene otra.
  static Future<void> updateCategory(PantryCategory c) async {
    final db = await _db;
    final dup = await db.query(
      'pantry_categories',
      where: 'name = ? COLLATE NOCASE AND id != ?',
      whereArgs: [c.name.trim(), c.id],
    );
    if (dup.isNotEmpty) throw StateError('duplicate');
    await db.update(
      'pantry_categories',
      c.toMap(),
      where: 'id = ?',
      whereArgs: [c.id],
    );
  }

  /// Borra la categoría; sus productos quedan sin categoría.
  static Future<void> deleteCategory(int id) async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.update(
        'pantry_products',
        {'category_id': null},
        where: 'category_id = ?',
        whereArgs: [id],
      );
      await txn.delete('pantry_categories', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Números por categoría (clave null = sin categoría).
  static Future<Map<int?, CategoryStats>> categoryStats({
    DateTime? today,
  }) async {
    final db = await _db;
    final day = _day(today ?? DateTime.now());
    final products = await db.rawQuery(
      'SELECT category_id AS c, COUNT(*) AS n FROM pantry_products GROUP BY category_id',
    );
    // Lotes vigentes: con algo restante y que no se dan por agotados.
    final lots = await db.rawQuery(
      '''
      SELECT p.category_id AS c, COUNT(*) AS n,
             COUNT(DISTINCT l.product_id) AS prods
      FROM pantry_lots l JOIN pantry_products p ON p.id = l.product_id
      WHERE l.remaining > 0 AND (l.exhaust_on IS NULL OR l.exhaust_on > ?)
      GROUP BY p.category_id
    ''',
      [day],
    );
    final spent = await db.rawQuery('''
      SELECT p.category_id AS c, SUM(i.bought_qty * i.price) AS s
      FROM pantry_items i
      JOIN pantry_trips t ON t.id = i.trip_id
      JOIN pantry_products p ON p.id = i.product_id
      WHERE t.status = 'closed' AND i.bought = 1
      GROUP BY p.category_id
    ''');
    final out = <int?, CategoryStats>{};
    CategoryStats get(int? c) => out[c] ?? const CategoryStats();
    for (final r in products) {
      final c = r['c'] as int?;
      final g = get(c);
      out[c] = CategoryStats(
        products: r['n'] as int,
        inStock: g.inStock,
        lots: g.lots,
        spent: g.spent,
      );
    }
    for (final r in lots) {
      final c = r['c'] as int?;
      final g = get(c);
      out[c] = CategoryStats(
        products: g.products,
        inStock: r['prods'] as int,
        lots: r['n'] as int,
        spent: g.spent,
      );
    }
    for (final r in spent) {
      final c = r['c'] as int?;
      final g = get(c);
      out[c] = CategoryStats(
        products: g.products,
        inStock: g.inStock,
        lots: g.lots,
        spent: _money((r['s'] as num?) ?? 0),
      );
    }
    return out;
  }

  static Future<List<PantryBrand>> getBrands() async {
    final db = await _db;
    final rows = await db.query(
      'pantry_brands',
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(PantryBrand.fromMap).toList();
  }

  static Future<PantryBrand> brandNamed(String name) async {
    final db = await _db;
    final clean = name.trim();
    final found = await db.query(
      'pantry_brands',
      where: 'name = ? COLLATE NOCASE',
      whereArgs: [clean],
    );
    if (found.isNotEmpty) return PantryBrand.fromMap(found.first);
    final now = DateTime.now();
    final id = await db.insert('pantry_brands', {
      'name': clean,
      'created_at': now.toIso8601String(),
    });
    return PantryBrand(id: id, name: clean, createdAt: now);
  }

  // ─── Productos ─────────────────────────────────────────────────────────────

  static Future<List<PantryProduct>> getProducts() async {
    final db = await _db;
    final rows = await db.query(
      'pantry_products',
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(PantryProduct.fromMap).toList();
  }

  /// Crea o actualiza. Si ya hay otro con el mismo nombre lanza
  /// [StateError].
  static Future<PantryProduct> saveProduct(PantryProduct p) async {
    final db = await _db;
    final dup = await db.query(
      'pantry_products',
      where: 'name = ? COLLATE NOCASE AND id != ?',
      whereArgs: [p.name.trim(), p.id ?? -1],
    );
    if (dup.isNotEmpty) throw StateError('duplicate');
    if (p.id == null) {
      final id = await db.insert('pantry_products', p.toMap());
      return PantryProduct.fromMap({...p.toMap(), 'id': id});
    }
    await db.update(
      'pantry_products',
      p.toMap(),
      where: 'id = ?',
      whereArgs: [p.id],
    );
    return p;
  }

  /// ¿Se usa en alguna despensa o hay existencias? (entonces no se borra).
  static Future<bool> productInUse(int id) async {
    final db = await _db;
    for (final t in ['pantry_items', 'pantry_lots']) {
      final r = await db.rawQuery(
        'SELECT COUNT(*) AS n FROM $t WHERE product_id = ?',
        [id],
      );
      if (((r.first['n'] as int?) ?? 0) > 0) return true;
    }
    return false;
  }

  static Future<void> deleteProduct(int id) async {
    final db = await _db;
    await db.delete('pantry_products', where: 'id = ?', whereArgs: [id]);
  }

  // ─── Fondos ────────────────────────────────────────────────────────────────

  /// Gastos de categoría Despensa (pagados y pendientes) con lo que ya
  /// ocupan sus despensas. No incluye los gastos de excedente que crea el
  /// propio módulo.
  static Future<List<PantryFund>> getFunds() async {
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT t.id, t.description, t.amount, t.date, t.is_paid,
        COALESCE((
          SELECT SUM(CASE WHEN p.status = 'closed' THEN p.covered ELSE p.budget END)
          FROM pantry_trips p WHERE p.fund_tx_id = t.id
        ), 0) AS used
      FROM transactions t
      WHERE t.category = ? AND t.is_income = 0
        AND t.id NOT IN (
          SELECT overage_tx_id FROM pantry_trips WHERE overage_tx_id IS NOT NULL
        )
      ORDER BY t.date DESC
    ''',
      [kPantryCategory],
    );
    return rows
        .map(
          (r) => PantryFund(
            txId: r['id'] as int,
            description: r['description'] as String,
            amount: (r['amount'] as num).toDouble(),
            date: DateTime.parse(r['date'] as String),
            isPaid: r['is_paid'] == 1,
            used: (r['used'] as num).toDouble(),
          ),
        )
        .toList();
  }

  // ─── Despensas ─────────────────────────────────────────────────────────────

  static Future<List<PantryTrip>> getTrips() async {
    final db = await _db;
    final rows = await db.query('pantry_trips', orderBy: 'date DESC, id DESC');
    return rows.map(PantryTrip.fromMap).toList();
  }

  static Future<PantryTrip?> getTrip(int id) async {
    final db = await _db;
    final rows = await db.query(
      'pantry_trips',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : PantryTrip.fromMap(rows.first);
  }

  /// Lo libre del fondo [fundTxId] sin contar la despensa [exceptTrip].
  static Future<double> _fundFree(
    DatabaseExecutor db,
    int fundTxId, {
    int? exceptTrip,
  }) async {
    final fund = await db.query(
      'transactions',
      columns: ['amount', 'is_paid'],
      where: 'id = ?',
      whereArgs: [fundTxId],
    );
    if (fund.isEmpty) return 0;
    final used = await db.rawQuery(
      '''
      SELECT COALESCE(SUM(CASE WHEN status = 'closed' THEN covered ELSE budget END), 0) AS u
      FROM pantry_trips WHERE fund_tx_id = ? AND id != ?
    ''',
      [fundTxId, exceptTrip ?? -1],
    );
    return (fund.first['amount'] as num).toDouble() -
        (used.first['u'] as num).toDouble();
  }

  static Future<bool> _fundPaid(DatabaseExecutor db, int fundTxId) async {
    final r = await db.query(
      'transactions',
      columns: ['is_paid'],
      where: 'id = ?',
      whereArgs: [fundTxId],
    );
    return r.isNotEmpty && r.first['is_paid'] == 1;
  }

  /// Ajusta los presupuestos de las despensas abiertas a lo que hoy tiene
  /// cada fondo (si se editó su monto en Presupuesto):
  /// - La que sigue al fondo (tomó todo lo libre) recibe lo que quede, suba
  ///   o baje.
  /// - Si aun así no alcanza, se recorta de la más reciente a la más vieja.
  /// Los fondos pendientes o borrados no se tocan (la despensa queda "sin
  /// fondo" hasta reasignarle uno). Devuelve los cambios hechos.
  static Future<List<BudgetAdjustment>> reconcileFunds() async {
    final db = await _db;
    return db.transaction((txn) async {
      final open =
          (await txn.query(
            'pantry_trips',
            where: "status != 'closed'",
            orderBy: 'id ASC',
          )).map(PantryTrip.fromMap).toList();
      final byFund = <int, List<PantryTrip>>{};
      for (final t in open) {
        byFund.putIfAbsent(t.fundTxId, () => []).add(t);
      }
      final out = <BudgetAdjustment>[];
      for (final entry in byFund.entries) {
        final fund = await txn.query(
          'transactions',
          columns: ['amount', 'is_paid'],
          where: 'id = ?',
          whereArgs: [entry.key],
        );
        if (fund.isEmpty || fund.first['is_paid'] != 1) continue;
        final closed = await txn.rawQuery(
          '''SELECT COALESCE(SUM(covered), 0) AS c FROM pantry_trips
             WHERE fund_tx_id = ? AND status = 'closed' ''',
          [entry.key],
        );
        final available = ((fund.first['amount'] as num).toDouble() -
                (closed.first['c'] as num).toDouble())
            .clamp(0.0, double.infinity);
        final trips = entry.value;
        final budgets = {for (final t in trips) t.id!: t.budget};
        // La última que sigue al fondo se queda con lo que reste.
        final follower = trips.lastWhere(
          (t) => t.followsFund,
          orElse: () => trips.first,
        );
        if (follower.followsFund) {
          final others = trips
              .where((t) => t.id != follower.id)
              .fold(0.0, (s, t) => s + t.budget);
          budgets[follower.id!] = (available - others).clamp(
            0.0,
            double.infinity,
          );
        }
        // Si no alcanza, recortar de la más reciente hacia atrás.
        var excess = budgets.values.fold(0.0, (s, b) => s + b) - available;
        for (final t in trips.reversed) {
          if (excess <= 0.005) break;
          final cut = excess < budgets[t.id!]! ? excess : budgets[t.id!]!;
          budgets[t.id!] = budgets[t.id!]! - cut;
          excess -= cut;
        }
        for (final t in trips) {
          final b = _money(budgets[t.id!]!);
          if ((b - t.budget).abs() < 0.005) continue;
          await txn.update(
            'pantry_trips',
            {'budget': b},
            where: 'id = ?',
            whereArgs: [t.id],
          );
          out.add(BudgetAdjustment(t.id!, t.budget, b));
        }
      }
      return out;
    });
  }

  /// Crea una despensa apartando [PantryTrip.budget] del fondo. El fondo
  /// debe estar pagado y tener ese monto libre.
  static Future<PantryTrip> createTrip(PantryTrip t) async {
    final db = await _db;
    return db.transaction((txn) async {
      final fund = await txn.query(
        'transactions',
        where: 'id = ?',
        whereArgs: [t.fundTxId],
      );
      if (fund.isEmpty || fund.first['is_paid'] != 1) {
        throw StateError('fund-not-available');
      }
      final free = await _fundFree(txn, t.fundTxId);
      if (t.budget <= 0 || t.budget > free + 0.005) {
        throw StateError('over-fund');
      }
      final map = {
        ...t.toMap(),
        'follows_fund': t.budget >= free - 0.005 ? 1 : 0,
      };
      final id = await txn.insert('pantry_trips', map);
      return PantryTrip.fromMap({...map, 'id': id});
    });
  }

  /// Cambia el monto apartado, la fecha y (opcional) el fondo de una
  /// despensa abierta. Si toma todo lo libre del fondo, lo sigue.
  static Future<void> updateTrip(
    int tripId, {
    required double budget,
    required DateTime date,
    int? fundTxId,
  }) async {
    final db = await _db;
    await db.transaction((txn) async {
      final trip = await txn.query(
        'pantry_trips',
        where: 'id = ?',
        whereArgs: [tripId],
      );
      if (trip.isEmpty) return;
      final t = PantryTrip.fromMap(trip.first);
      if (t.isClosed) throw StateError('closed');
      final fund = fundTxId ?? t.fundTxId;
      if (!await _fundPaid(txn, fund)) throw StateError('fund-not-available');
      final free = await _fundFree(txn, fund, exceptTrip: tripId);
      if (budget <= 0 || budget > free + 0.005) throw StateError('over-fund');
      await txn.update(
        'pantry_trips',
        {
          'budget': budget,
          'date': _day(date),
          'fund_tx_id': fund,
          'follows_fund': budget >= free - 0.005 ? 1 : 0,
        },
        where: 'id = ?',
        whereArgs: [tripId],
      );
    });
  }

  static Future<void> setTripStatus(int tripId, TripStatus status) async {
    assert(status != TripStatus.closed, 'usa closeTrip');
    final db = await _db;
    await db.update(
      'pantry_trips',
      {'status': status.name},
      where: "id = ? AND status != 'closed'",
      whereArgs: [tripId],
    );
  }

  /// Borra una despensa. Si estaba cerrada también quita su ticket, sus
  /// lotes y el gasto de excedente (el fondo recupera lo que había usado).
  static Future<void> deleteTrip(int tripId) async {
    final db = await _db;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'pantry_trips',
        where: 'id = ?',
        whereArgs: [tripId],
      );
      if (rows.isEmpty) return;
      final t = PantryTrip.fromMap(rows.first);
      if (t.overageTxId != null) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [t.overageTxId],
        );
      }
      await txn.delete(
        'pantry_lots',
        where: 'trip_id = ?',
        whereArgs: [tripId],
      );
      await txn.delete(
        'pantry_items',
        where: 'trip_id = ?',
        whereArgs: [tripId],
      );
      await txn.delete('pantry_trips', where: 'id = ?', whereArgs: [tripId]);
    });
  }

  // ─── Renglones ─────────────────────────────────────────────────────────────

  static Future<List<PantryItem>> getItems(int tripId) async {
    final db = await _db;
    final rows = await db.query(
      'pantry_items',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      orderBy: 'id ASC',
    );
    return rows.map(PantryItem.fromMap).toList();
  }

  static Future<bool> _tripIsOpen(DatabaseExecutor db, int tripId) async {
    final r = await db.query(
      'pantry_trips',
      columns: ['status'],
      where: 'id = ?',
      whereArgs: [tripId],
    );
    return r.isNotEmpty && r.first['status'] != 'closed';
  }

  /// Crea o actualiza un renglón (solo en despensas abiertas).
  static Future<PantryItem> saveItem(PantryItem item) async {
    final db = await _db;
    if (!await _tripIsOpen(db, item.tripId)) throw StateError('closed');
    if (item.id == null) {
      final id = await db.insert('pantry_items', item.toMap());
      return PantryItem.fromMap({...item.toMap(), 'id': id});
    }
    await db.update(
      'pantry_items',
      item.toMap(),
      where: 'id = ?',
      whereArgs: [item.id],
    );
    return item;
  }

  static Future<void> deleteItem(PantryItem item) async {
    final db = await _db;
    if (!await _tripIsOpen(db, item.tripId)) throw StateError('closed');
    await db.delete('pantry_items', where: 'id = ?', whereArgs: [item.id]);
  }

  // ─── Cerrar despensa (ticket virtual) ──────────────────────────────────────

  /// Cierra y paga la despensa en una sola transacción:
  /// 1. Total = suma de lo surtido.
  /// 2. El fondo cubre hasta lo que tenga libre (lo apartado + lo que sobre);
  ///    si no alcanza se crea UN gasto pagado por el excedente.
  /// 3. Lo surtido entra a casa como lotes.
  /// 4. Los precios reales pasan a ser el precio del producto.
  ///
  /// Es idempotente: si ya estaba cerrada no hace nada y devuelve false, así
  /// que confirmar dos veces nunca duplica el gasto ni las existencias.
  static Future<bool> closeTrip(
    int tripId, {
    required String overageDescription,
    DateTime? now,
  }) async {
    final db = await _db;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'pantry_trips',
        where: 'id = ?',
        whereArgs: [tripId],
      );
      if (rows.isEmpty) return false;
      final trip = PantryTrip.fromMap(rows.first);
      if (trip.isClosed) return false;
      if (!await _fundPaid(txn, trip.fundTxId)) {
        throw StateError('fund-not-available');
      }

      final items =
          (await txn.query(
            'pantry_items',
            where: 'trip_id = ?',
            whereArgs: [tripId],
          )).map(PantryItem.fromMap).toList();
      final bought = items.where((i) => i.bought && i.boughtQty > 0).toList();
      final total = _money(bought.fold(0.0, (s, i) => s + i.boughtSubtotal));

      final available = await _fundFree(txn, trip.fundTxId, exceptTrip: tripId);
      final covered = _money(
        total.clamp(0, available.clamp(0, double.infinity)),
      );
      final overage = _money(total - covered);

      int? overageId;
      if (overage > 0) {
        overageId = await txn.insert(
          'transactions',
          Transaction(
            description: overageDescription,
            amount: overage,
            isIncome: false,
            date: trip.date,
            category: kPantryCategory,
            isPaid: true,
          ).toMap(),
        );
      }

      final products = {
        for (final r in await txn.query('pantry_products'))
          r['id'] as int: PantryProduct.fromMap(r),
      };
      for (final i in bought) {
        final p = products[i.productId];
        final cycle = p != null && p.isBasic ? p.cycleDays : null;
        await txn.insert(
          'pantry_lots',
          PantryLot(
            productId: i.productId,
            tripId: tripId,
            qty: i.boughtQty,
            remaining: i.boughtQty,
            unitPrice: i.price,
            boughtAt: trip.date,
            expiresOn: i.expiresOn,
            exhaustOn:
                cycle == null
                    ? null
                    : DateTime(
                      trip.date.year,
                      trip.date.month,
                      trip.date.day + cycle,
                    ),
          ).toMap(),
        );
        if (i.priceIsReal && p != null) {
          await txn.update(
            'pantry_products',
            {'price': i.price},
            where: 'id = ?',
            whereArgs: [p.id],
          );
        }
      }

      await txn.update(
        'pantry_trips',
        {
          'status': TripStatus.closed.name,
          'total': total,
          'covered': covered,
          'overage_tx_id': overageId,
          'closed_at': (now ?? DateTime.now()).toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [tripId],
      );
      return true;
    });
  }

  static double _money(num v) => (v * 100).round() / 100;

  // ─── Inventario ────────────────────────────────────────────────────────────

  /// Lotes con algo restante (incluye los que ya se dan por agotados, para
  /// poder decir "aún queda").
  static Future<List<PantryLot>> getLots() async {
    final db = await _db;
    final rows = await db.query(
      'pantry_lots',
      where: 'remaining > 0',
      orderBy: 'bought_at ASC, id ASC',
    );
    return rows.map(PantryLot.fromMap).toList();
  }

  /// Fecha de la última compra de cada producto.
  static Future<Map<int, DateTime>> lastPurchases() async {
    final db = await _db;
    final rows = await db.rawQuery(
      'SELECT product_id, MAX(bought_at) AS d FROM pantry_lots GROUP BY product_id',
    );
    return {
      for (final r in rows)
        r['product_id'] as int: DateTime.parse(r['d'] as String),
    };
  }

  /// Saca [qty] (o todo lo que quede si es null) del producto, del lote más
  /// viejo al más nuevo, y registra la salida. Solo toma lotes vigentes.
  static Future<void> consume(
    int productId,
    PantryMoveKind kind, {
    double? qty,
    DateTime? today,
  }) async {
    final day = today ?? DateTime.now();
    final db = await _db;
    await db.transaction((txn) async {
      final lots =
          (await txn.query(
            'pantry_lots',
            where: 'product_id = ? AND remaining > 0',
            whereArgs: [productId],
            orderBy: 'bought_at ASC, id ASC',
          )).map(PantryLot.fromMap).where((l) => !l.isExpiredOn(day)).toList();
      var left = qty ?? double.infinity;
      var taken = 0.0;
      var value = 0.0;
      for (final l in lots) {
        if (left <= 0) break;
        final take = left < l.remaining ? left : l.remaining;
        await txn.update(
          'pantry_lots',
          {'remaining': l.remaining - take},
          where: 'id = ?',
          whereArgs: [l.id],
        );
        left -= take;
        taken += take;
        value += take * l.unitPrice;
      }
      if (taken <= 0) return;
      await txn.insert('pantry_moves', {
        'product_id': productId,
        'kind': kind.name,
        'qty': taken,
        'value': _money(value),
        'date': _day(day),
      });
    });
  }

  /// "Aún queda": el lote deja de darse por agotado automáticamente.
  static Future<void> keepLot(int lotId) async {
    final db = await _db;
    await db.update(
      'pantry_lots',
      {'exhaust_on': null},
      where: 'id = ?',
      whereArgs: [lotId],
    );
  }

  /// Cambia (o quita) la caducidad de un lote.
  static Future<void> setLotExpiry(int lotId, DateTime? date) async {
    final db = await _db;
    await db.update(
      'pantry_lots',
      {'expires_on': date == null ? null : _day(date)},
      where: 'id = ?',
      whereArgs: [lotId],
    );
  }

  /// "Ya se acabó" para un lote que se daba por agotado: se cierra sin
  /// registrar salida (su consumo ya se había estimado).
  static Future<void> dismissLot(int lotId) async {
    final db = await _db;
    await db.update(
      'pantry_lots',
      {'remaining': 0},
      where: 'id = ?',
      whereArgs: [lotId],
    );
  }

  static Future<List<PantryMove>> getMoves({DateTime? from}) async {
    final db = await _db;
    final rows = await db.query(
      'pantry_moves',
      where: from == null ? null : 'date >= ?',
      whereArgs: from == null ? null : [_day(from)],
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(PantryMove.fromMap).toList();
  }

  // ─── Comparador de precios ─────────────────────────────────────────────────

  /// Precios REALES de tickets cerrados, por producto y lugar.
  static Future<List<PriceStat>> priceStats() async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT i.product_id, t.place_id, i.price, t.date, t.id AS trip_id
      FROM pantry_items i JOIN pantry_trips t ON t.id = i.trip_id
      WHERE t.status = 'closed' AND i.bought = 1 AND i.price_is_real = 1
        AND i.bought_qty > 0
      ORDER BY t.date ASC, t.id ASC
    ''');
    final map = <(int, int), List<(double, DateTime)>>{};
    for (final r in rows) {
      map
          .putIfAbsent((r['product_id'] as int, r['place_id'] as int), () => [])
          .add((
            (r['price'] as num).toDouble(),
            DateTime.parse(r['date'] as String),
          ));
    }
    return [
      for (final e in map.entries)
        PriceStat(
          productId: e.key.$1,
          placeId: e.key.$2,
          last: e.value.last.$1,
          min: e.value.map((x) => x.$1).reduce((a, b) => a < b ? a : b),
          avg: e.value.fold(0.0, (s, x) => s + x.$1) / e.value.length,
          count: e.value.length,
          lastDate: e.value.last.$2,
        ),
    ];
  }
}
