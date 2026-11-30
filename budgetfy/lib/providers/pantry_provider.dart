import 'package:flutter/foundation.dart';
import '../models/pantry.dart';
import '../services/pantry_service.dart';

/// Básico que toca comprar en una despensa nueva.
class PantrySuggestion {
  final PantryProduct product;

  /// Lo que se estima que queda en casa.
  final double inStock;
  final DateTime? lastBought;

  const PantrySuggestion({
    required this.product,
    required this.inStock,
    this.lastBought,
  });

  /// Cantidad habitual menos lo que aún hay (mínimo 0).
  double get suggestedQty {
    final q = product.usualQty - inStock;
    return q > 0 ? product.unit.round(q) : 0;
  }
}

/// Estado del módulo Despensa. Los fondos dependen de los movimientos, así
/// que tras cambiar algo en Finanzas hay que llamar a [load] (o
/// [refreshFunds]); y tras cerrar/borrar una despensa, recargar Finanzas
/// (puede haber creado/borrado un gasto de excedente).
class PantryProvider extends ChangeNotifier {
  List<PantryProduct> _products = [];
  List<PantryPlace> _places = [];
  List<PantryCategory> _categories = [];
  List<PantryBrand> _brands = [];
  Map<int?, CategoryStats> _categoryStats = {};
  List<PantryTrip> _trips = [];
  List<PantryFund> _funds = [];
  List<PantryLot> _lots = [];
  List<PantryMove> _moves = [];
  List<PriceStat> _prices = [];
  Map<int, DateTime> _lastBought = {};
  bool _loaded = false;

  /// Para fijar "hoy" en pruebas.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  bool get loaded => _loaded;
  List<PantryProduct> get products => List.unmodifiable(_products);
  List<PantryPlace> get places => List.unmodifiable(_places);
  List<PantryCategory> get categories => List.unmodifiable(_categories);
  List<PantryBrand> get brands => List.unmodifiable(_brands);

  /// Números de la categoría (null = sin categoría).
  CategoryStats statsOf(int? categoryId) =>
      _categoryStats[categoryId] ?? const CategoryStats();
  List<PantryTrip> get trips => List.unmodifiable(_trips);
  List<PantryFund> get funds => List.unmodifiable(_funds);
  List<PantryLot> get lots => List.unmodifiable(_lots);
  List<PantryMove> get moves => List.unmodifiable(_moves);
  List<PriceStat> get prices => List.unmodifiable(_prices);

  DateTime get today {
    final n = clock();
    return DateTime(n.year, n.month, n.day);
  }

  /// Ajustes automáticos pendientes de mostrar (por despensa).
  final Map<int, BudgetAdjustment> _adjustments = {};

  BudgetAdjustment? adjustmentOf(int tripId) => _adjustments[tripId];

  void dismissAdjustment(int tripId) {
    if (_adjustments.remove(tripId) != null) notifyListeners();
  }

  /// ¿El fondo de la despensa sigue pagado y existe? Si no, no se puede
  /// cerrar hasta asignarle otro.
  bool hasFund(PantryTrip t) => fund(t.fundTxId)?.isPaid ?? false;

  Future<void> load() async {
    try {
      // Primero alinear las despensas abiertas con el monto actual de sus
      // fondos (pudo cambiar en Presupuesto).
      for (final a in await PantryService.reconcileFunds()) {
        final prev = _adjustments[a.tripId];
        _adjustments[a.tripId] = BudgetAdjustment(
          a.tripId,
          prev?.from ?? a.from,
          a.to,
        );
      }
      final monthStart = DateTime(today.year, today.month - 2, 1);
      _products = await PantryService.getProducts();
      _places = await PantryService.getPlaces();
      _categories = await PantryService.getCategories();
      _brands = await PantryService.getBrands();
      _categoryStats = await PantryService.categoryStats(today: today);
      _trips = await PantryService.getTrips();
      _funds = await PantryService.getFunds();
      _lots = await PantryService.getLots();
      _moves = await PantryService.getMoves(from: monthStart);
      _prices = await PantryService.priceStats();
      _lastBought = await PantryService.lastPurchases();
    } catch (e) {
      debugPrint('No se pudo cargar la despensa: $e');
    }
    _loaded = true;
    notifyListeners();
  }

  /// Tras cambios en Finanzas: los fondos (y con ellos los presupuestos de
  /// las despensas abiertas) pudieron cambiar.
  Future<void> refreshFunds() => load();

  // ─── Consultas ─────────────────────────────────────────────────────────────

  PantryProduct? product(int id) {
    for (final p in _products) {
      if (p.id == id) return p;
    }
    return null;
  }

  PantryCategory? category(int? id) {
    if (id == null) return null;
    for (final c in _categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  PantryBrand? brand(int? id) {
    if (id == null) return null;
    for (final b in _brands) {
      if (b.id == id) return b;
    }
    return null;
  }

  /// ¿El producto es de una categoría perecedera?
  bool isPerishable(PantryProduct p) =>
      category(p.categoryId)?.perishable ?? false;

  /// Caducidad sugerida para lo comprado el día [bought] (null si no aplica).
  DateTime? suggestedExpiry(PantryProduct p, DateTime bought) {
    final c = category(p.categoryId);
    if (c == null || !c.perishable || c.shelfLifeDays <= 0) return null;
    return DateTime(bought.year, bought.month, bought.day + c.shelfLifeDays);
  }

  /// Lotes en casa que caducan en [days] días o menos (incluye caducados).
  List<PantryLot> expiringLots({int days = 3}) =>
      activeLots
          .where((l) => (l.daysToExpire(today) ?? 1 << 30) <= days)
          .toList()
        ..sort((a, b) => a.expiresOn!.compareTo(b.expiresOn!));

  PantryPlace? place(int id) {
    for (final p in _places) {
      if (p.id == id) return p;
    }
    return null;
  }

  PantryFund? fund(int txId) {
    for (final f in _funds) {
      if (f.txId == txId) return f;
    }
    return null;
  }

  /// Fondos pagados con dinero libre: de estos sale una despensa nueva.
  List<PantryFund> get availableFunds =>
      _funds.where((f) => f.isPaid && f.free > 0.004).toList();

  /// El próximo fondo a usar: el más antiguo ya pagado que tenga dinero
  /// libre. Las despensas nuevas solo pueden salir de este.
  PantryFund? get nextFund {
    final list =
        availableFunds..sort((a, b) {
          final c = a.date.compareTo(b.date);
          return c != 0 ? c : a.txId.compareTo(b.txId);
        });
    return list.isEmpty ? null : list.first;
  }

  /// Todos los fondos (pagados y pendientes), del más reciente al más viejo.
  List<PantryFund> get fundsByDate => [..._funds]..sort((a, b) {
    final c = b.date.compareTo(a.date);
    return c != 0 ? c : b.txId.compareTo(a.txId);
  });

  /// Despensas que salieron de un fondo.
  List<PantryTrip> tripsOf(int fundTxId) =>
      _trips.where((t) => t.fundTxId == fundTxId).toList();

  /// Fondos aún pendientes (dinero futuro): se muestran, no se usan.
  List<PantryFund> get pendingFunds =>
      _funds.where((f) => !f.isPaid).toList()
        ..sort((a, b) => a.date.compareTo(b.date));

  double get freeMoney => availableFunds.fold(0.0, (s, f) => s + f.free);

  /// Apartado en despensas que aún no se cierran.
  double get reservedMoney =>
      _trips.where((t) => !t.isClosed).fold(0.0, (s, t) => s + t.budget);

  List<PantryTrip> get openTrips => _trips.where((t) => !t.isClosed).toList();
  List<PantryTrip> get closedTrips => _trips.where((t) => t.isClosed).toList();

  /// Gastado en tickets cerrados del mes de [day].
  double spentInMonth(DateTime day) => closedTrips
      .where((t) => t.date.year == day.year && t.date.month == day.month)
      .fold(0.0, (s, t) => s + t.total);

  /// Merma (valor) del mes de [day].
  double wasteInMonth(DateTime day) => _moves
      .where(
        (m) =>
            m.kind == PantryMoveKind.waste &&
            m.date.year == day.year &&
            m.date.month == day.month,
      )
      .fold(0.0, (s, m) => s + m.value);

  /// Lo que se estima que hay hoy (o en [on]) de un producto.
  double stockOf(int productId, {DateTime? on}) => _lots
      .where((l) => l.productId == productId)
      .fold(0.0, (s, l) => s + l.remainingOn(on ?? today));

  /// Lotes vigentes (lo que hay en casa).
  List<PantryLot> get activeLots =>
      _lots.where((l) => !l.isExpiredOn(today)).toList();

  /// Lotes de básicos que ya se dan por agotados pero no se han confirmado.
  /// Solo los de los últimos 30 días, para no acumular pendientes viejos.
  List<PantryLot> get assumedEmptyLots {
    final limit = today.subtract(const Duration(days: 30));
    return _lots
        .where((l) => l.isExpiredOn(today) && !l.exhaustOn!.isBefore(limit))
        .toList();
  }

  DateTime? lastBought(int productId) => _lastBought[productId];

  /// Básicos que tocan para una despensa del día [date]: nunca comprados o
  /// cuyo ciclo ya se cumplió para esa fecha.
  List<PantrySuggestion> suggestionsFor(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final out = <PantrySuggestion>[];
    for (final p in _products.where((p) => p.isBasic && p.id != null)) {
      final last = _lastBought[p.id!];
      final due =
          last == null ||
          !DateTime(last.year, last.month, last.day + p.cycleDays).isAfter(day);
      if (!due) continue;
      out.add(
        PantrySuggestion(
          product: p,
          inStock: stockOf(p.id!, on: day),
          lastBought: last,
        ),
      );
    }
    return out;
  }

  /// Precios reales de un producto por lugar, del más barato al más caro
  /// (según el último precio visto).
  List<PriceStat> pricesOf(int productId) =>
      _prices.where((s) => s.productId == productId).toList()
        ..sort((a, b) => a.last.compareTo(b.last));

  // ─── Cambios ───────────────────────────────────────────────────────────────

  Future<PantryPlace> placeNamed(String name) async {
    final p = await PantryService.placeNamed(name);
    _places = await PantryService.getPlaces();
    notifyListeners();
    return p;
  }

  Future<PantryCategory> categoryNamed(String name) async {
    final c = await PantryService.categoryNamed(name);
    await load();
    return c;
  }

  Future<void> updateCategory(PantryCategory c) async {
    await PantryService.updateCategory(c);
    await load();
  }

  Future<void> deleteCategory(PantryCategory c) async {
    await PantryService.deleteCategory(c.id!);
    await load();
  }

  Future<PantryBrand> brandNamed(String name) async {
    final b = await PantryService.brandNamed(name);
    _brands = await PantryService.getBrands();
    notifyListeners();
    return b;
  }

  Future<void> setLotExpiry(int lotId, DateTime? date) async {
    await PantryService.setLotExpiry(lotId, date);
    await load();
  }

  Future<PantryProduct> saveProduct(PantryProduct p) async {
    final saved = await PantryService.saveProduct(p);
    await load();
    return saved;
  }

  /// false si no se puede borrar porque ya tiene historial.
  Future<bool> deleteProduct(PantryProduct p) async {
    if (p.id == null || await PantryService.productInUse(p.id!)) return false;
    await PantryService.deleteProduct(p.id!);
    await load();
    return true;
  }

  Future<PantryTrip> createTrip(PantryTrip t) async {
    final trip = await PantryService.createTrip(t);
    await load();
    return trip;
  }

  Future<void> updateTrip(
    int tripId, {
    required double budget,
    required DateTime date,
    int? fundTxId,
  }) async {
    await PantryService.updateTrip(
      tripId,
      budget: budget,
      date: date,
      fundTxId: fundTxId,
    );
    _adjustments.remove(tripId);
    await load();
  }

  Future<void> startShopping(int tripId) async {
    await PantryService.setTripStatus(tripId, TripStatus.shopping);
    await load();
  }

  Future<void> backToPlanning(int tripId) async {
    await PantryService.setTripStatus(tripId, TripStatus.created);
    await load();
  }

  /// true si se cerró ahora; false si ya estaba cerrada.
  Future<bool> closeTrip(
    int tripId, {
    required String overageDescription,
  }) async {
    final done = await PantryService.closeTrip(
      tripId,
      overageDescription: overageDescription,
      now: clock(),
    );
    await load();
    return done;
  }

  Future<void> deleteTrip(int tripId) async {
    await PantryService.deleteTrip(tripId);
    await load();
  }

  Future<void> consume(
    int productId,
    PantryMoveKind kind, {
    double? qty,
  }) async {
    await PantryService.consume(productId, kind, qty: qty, today: today);
    await load();
  }

  Future<void> keepLot(int lotId) async {
    await PantryService.keepLot(lotId);
    await load();
  }

  Future<void> dismissLot(int lotId) async {
    await PantryService.dismissLot(lotId);
    await load();
  }
}
