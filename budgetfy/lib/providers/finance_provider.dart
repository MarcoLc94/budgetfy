import 'package:flutter/material.dart';
import '../core/period.dart';
import '../models/payment_allocation.dart';
import '../models/recurring_series.dart';
import '../models/transaction.dart';
import '../services/database_service.dart';
import '../services/recurrence.dart';

class MonthData {
  final int month;
  final List<Transaction> transactions;

  const MonthData({required this.month, required this.transactions});

  double get income => transactions
      .where((t) => t.isIncome)
      .fold(0.0, (sum, t) => sum + t.amount);

  double get expenses => transactions
      .where((t) => !t.isIncome)
      .fold(0.0, (sum, t) => sum + t.amount);

  /// Egresos con categoría Ahorro: restan del balance (no están disponibles)
  /// pero se muestran aparte de los gastos.
  double get savings => transactions
      .where((t) => !t.isIncome && t.category == kSavingsCategory)
      .fold(0.0, (sum, t) => sum + t.amount);

  /// Gastos reales, sin contar el ahorro.
  double get spending => expenses - savings;

  double get balance => income - expenses;

  bool get isEmpty => transactions.isEmpty;
}

/// Serie recurrente: todas las instancias generadas por un mismo movimiento
/// recurrente (agrupadas por descripción, monto, tipo y frecuencia).
class RecurringGroup {
  final Transaction sample;
  final List<Transaction> instances;

  /// Plantilla de la serie (fecha de fin, etc.); null en filas legadas.
  final RecurringSeries? series;

  const RecurringGroup({
    required this.sample,
    required this.instances,
    this.series,
  });

  int get count => instances.length;
  double get total => instances.fold(0.0, (s, t) => s + t.amount);
}

class FinanceProvider extends ChangeNotifier {
  int _year = DateTime.now().year;

  /// Ventana de fechas cargada en memoria: el año activo más un margen
  /// (o lo que haga falta para cubrir el periodo visible en el dashboard).
  DateTime _from = DateTime(DateTime.now().year - 1, 12, 1);
  DateTime _to = DateTime(DateTime.now().year + 1, 1, 31);
  int _loadSeq = 0;
  List<Transaction> _transactions = [];
  Map<String, RecurringSeries> _series = {};
  List<PaymentAllocation> _allocations = [];

  /// Movimientos ligados por pagos con origen (pueden estar fuera de la
  /// ventana cargada), para mostrar sus nombres y fechas.
  Map<int, Transaction> _linked = {};
  bool _isLoading = false;

  int get year => _year;
  bool get isLoading => _isLoading;

  /// Todo lo cargado (incluye el margen fuera del año activo).
  List<Transaction> get transactions => List.unmodifiable(_transactions);

  /// Solo lo del año activo (totales anuales, meses, recurrentes).
  Iterable<Transaction> get _yearTxs =>
      _transactions.where((t) => t.date.year == _year);

  /// Movimientos dentro de [p] (debe estar cubierto; ver [ensureCovers]).
  List<Transaction> transactionsIn(Period p) =>
      _transactions.where((t) => p.contains(t.date)).toList();
  RecurringSeries? seriesOf(Transaction t) =>
      t.recurringGroupId == null ? null : _series[t.recurringGroupId];

  /// Fecha original de un pago recurrente que se adelantó (anticipo o fin
  /// de semana); null si se paga en su fecha.
  DateTime? originalDateOf(Transaction t) {
    final series = seriesOf(t);
    return series == null ? null : nominalDateFor(series, t.date);
  }

  double get totalIncome =>
      _yearTxs.where((t) => t.isIncome).fold(0.0, (s, t) => s + t.amount);

  double get totalExpenses =>
      _yearTxs.where((t) => !t.isIncome).fold(0.0, (s, t) => s + t.amount);

  double get yearBalance => totalIncome - totalExpenses;

  List<MonthData> get monthsData => List.generate(
    12,
    (i) => MonthData(
      month: i + 1,
      transactions: _yearTxs.where((t) => t.date.month == i + 1).toList(),
    ),
  );

  MonthData getMonthData(int month) => MonthData(
    month: month,
    transactions:
        _yearTxs.where((t) => t.date.month == month).toList()
          ..sort((a, b) => b.date.compareTo(a.date)),
  );

  /// Carga el año (con un mes de margen a cada lado), generando antes las
  /// repeticiones de las series recurrentes que aún no existan.
  Future<void> loadYear(int year) =>
      _loadWindow(year, DateTime(year - 1, 12, 1), DateTime(year + 1, 1, 31));

  /// Garantiza que [start]..[end] esté cargado; si no, recentra la ventana
  /// en el año del periodo.
  Future<void> ensureCovers(DateTime start, DateTime end) async {
    if (!dayOf(start).isBefore(_from) && !dayOf(end).isAfter(_to)) return;
    final y = Period(start, end).middle.year;
    var from = DateTime(y - 1, 12, 1);
    var to = DateTime(y + 1, 1, 31);
    if (start.isBefore(from)) from = dayOf(start);
    if (end.isAfter(to)) to = dayOf(end);
    await _loadWindow(y, from, to);
  }

  /// Recarga la ventana actual (tras agregar/editar/borrar).
  Future<void> _reload() => _loadWindow(_year, _from, _to);

  /// Recarga lo visible (p. ej. tras recibir cambios de la nube).
  Future<void> reload() => _reload();

  Future<void> _loadWindow(int year, DateTime from, DateTime to) async {
    final seq = ++_loadSeq;
    _isLoading = true;
    _year = year;
    _from = from;
    _to = to;
    notifyListeners();
    List<Transaction> loaded;
    Map<String, RecurringSeries> series;
    var allocations = <PaymentAllocation>[];
    var linked = <int, Transaction>{};
    try {
      await DatabaseService.ensureRecurringForRange(from, to);
      loaded = await DatabaseService.getByRange(from, to);
      loaded.sort((a, b) => b.date.compareTo(a.date));
      series = {for (final s in await DatabaseService.getAllSeries()) s.id: s};
      allocations = await DatabaseService.getAllocations();
      final ids = {
        for (final a in allocations) ...[a.expenseTxId, a.incomeTxId],
      };
      linked = {for (final t in await DatabaseService.getByIds(ids)) t.id!: t};
    } catch (e) {
      debugPrint('carga $from..$to falló: $e');
      loaded = [];
      series = {};
    }
    // Si llegó otra carga más reciente mientras esta corría, descartarla.
    if (seq != _loadSeq) return;
    _transactions = loaded;
    _series = series;
    _allocations = allocations;
    _linked = linked;
    _isLoading = false;
    notifyListeners();
  }

  /// Agrega un movimiento. Si es recurrente crea su serie; [until] es el
  /// último día en que se repite (null = sin fin). [payOffsetDays] y
  /// [adjustWeekend] ajustan el día real de pago (quincenal, catorcenal,
  /// mensual).
  Future<void> add(
    Transaction t, {
    DateTime? until,
    int payOffsetDays = 0,
    bool adjustWeekend = false,
  }) async {
    if (t.isRecurring) {
      final id = DatabaseService.newRecurringGroupId();
      await DatabaseService.createSeries(
        RecurringSeries.fromTemplate(
          id,
          t,
          endDate: until,
          payOffsetDays: payOffsetDays,
          adjustWeekend: adjustWeekend,
        ),
      );
    } else {
      await DatabaseService.insertTransaction(t);
    }
    await _reload();
  }

  Future<void> update(Transaction t) async {
    await DatabaseService.updateTransaction(t);
    await _reload();
  }

  /// Aplica los cambios de [edited] a su serie desde su fecha en adelante.
  Future<void> updateSeriesFrom(Transaction edited) async {
    final id = edited.recurringGroupId;
    if (id == null) return update(edited);
    // La instancia en sí puede traer además un cambio de fecha o de estado.
    await DatabaseService.updateTransaction(edited);
    await DatabaseService.updateSeriesFrom(
      id,
      edited.date,
      description: edited.description,
      amount: edited.amount,
      isIncome: edited.isIncome,
      category: edited.category,
    );
    await _reload();
  }

  /// Cambia la frecuencia o las reglas de pago desde [instance] en adelante:
  /// la serie original termina antes de ese pago y se crea una nueva con
  /// [template] (que ya trae descripción, monto, tipo, etc. editados).
  Future<void> replaceSeriesFrom(
    Transaction instance,
    Transaction template, {
    DateTime? until,
    int payOffsetDays = 0,
    bool adjustWeekend = false,
  }) async {
    final id = instance.recurringGroupId;
    if (id == null) return;
    final a = dayOf(instance.date);
    final b = dayOf(template.date);
    final split = a.isBefore(b) ? a : b;
    await DatabaseService.endSeriesBefore(id, split);
    await DatabaseService.createSeries(
      RecurringSeries.fromTemplate(
        DatabaseService.newRecurringGroupId(),
        template.copyWith(isRecurring: true),
        endDate: until,
        payOffsetDays: payOffsetDays,
        adjustWeekend: adjustWeekend,
      ),
    );
    await _reload();
  }

  /// Convierte un movimiento único en el primer pago de una serie nueva
  /// (empieza en la fecha de [template]). Ese primer pago conserva el estado
  /// pagado/pendiente que tenía el movimiento.
  Future<void> convertToRecurring(
    Transaction original,
    Transaction template, {
    DateTime? until,
    int payOffsetDays = 0,
    bool adjustWeekend = false,
  }) async {
    final id = DatabaseService.newRecurringGroupId();
    final series = RecurringSeries.fromTemplate(
      id,
      template,
      endDate: until,
      payOffsetDays: payOffsetDays,
      adjustWeekend: adjustWeekend,
    );
    if (original.id != null) {
      await DatabaseService.deleteTransaction(original.id!);
    }
    await DatabaseService.createSeries(series);
    await DatabaseService.setSeriesPaidOn(id, template.date, template.isPaid);
    await _reload();
  }

  /// Borra esta repetición y todas las siguientes; la serie termina antes.
  Future<void> deleteSeriesFrom(Transaction t) async {
    final id = t.recurringGroupId;
    if (id == null) {
      if (t.id != null) await delete(t.id!);
      return;
    }
    final day = DateTime(t.date.year, t.date.month, t.date.day);
    _transactions.removeWhere(
      (x) => x.recurringGroupId == id && !x.date.isBefore(day),
    );
    notifyListeners();
    await DatabaseService.endSeriesBefore(id, day);
    await _reload();
  }

  /// Marca pagado/pendiente. Se refleja al instante en memoria. Volver a
  /// pendiente quita sus pagos con origen (también lo hace un trigger en la
  /// BD).
  Future<void> setPaid(Transaction t, bool paid) async {
    if (t.id == null) return;
    final i = _transactions.indexWhere((x) => x.id == t.id);
    if (i >= 0) {
      _transactions[i] = _transactions[i].copyWith(isPaid: paid);
    }
    if (!paid) {
      _allocations = [
        for (final a in _allocations)
          if (a.expenseTxId != t.id && a.incomeTxId != t.id) a,
      ];
    }
    notifyListeners();
    await DatabaseService.setPaid(t.id!, paid);
    notifyListeners();
  }

  // ─── Pagos con origen ──────────────────────────────────────────────────────

  /// Con qué ingresos se pagó un gasto.
  List<PaymentAllocation> sourcesOf(Transaction expense) => [
    for (final a in _allocations)
      if (a.expenseTxId == expense.id) a,
  ];

  /// Qué gastos pagó un ingreso.
  List<PaymentAllocation> paidWith(Transaction income) => [
    for (final a in _allocations)
      if (a.incomeTxId == income.id) a,
  ];

  /// Cuánto de un ingreso ya se usó para pagar.
  double usedOf(Transaction income) =>
      paidWith(income).fold(0.0, (s, a) => s + a.amount);

  double remainingOf(Transaction income) {
    final r = income.amount - usedOf(income);
    return r > 0 ? r : 0;
  }

  /// Cuánto se ha abonado a un gasto con dinero de ingresos.
  double allocatedTo(Transaction expense) =>
      sourcesOf(expense).fold(0.0, (s, a) => s + a.amount);

  /// Gasto aún pendiente al que ya se le abonó una parte.
  bool isPartlyPaid(Transaction t) =>
      !t.isIncome &&
      !t.isPaid &&
      _allocations.any((a) => a.expenseTxId == t.id);

  /// Lo que en realidad ya salió/entró de un movimiento: todo si está
  /// pagado/recibido; si es un gasto pendiente, lo abonado.
  double realAmount(Transaction t) =>
      t.isPaid ? t.amount : (t.isIncome ? 0 : allocatedTo(t));

  /// Lo que falta por pagar/cobrar (descontando abonos).
  double pendingAmount(Transaction t) {
    final r = t.amount - realAmount(t);
    return r > 0 ? r : 0;
  }

  /// Gasto pagado con dinero de algún ingreso (se muestra como saldado).
  bool isSettled(Transaction t) =>
      !t.isIncome && t.isPaid && _allocations.any((a) => a.expenseTxId == t.id);

  /// Ingreso del que ya se tomó dinero para pagar algo.
  bool isPartlyUsed(Transaction t) =>
      t.isIncome && _allocations.any((a) => a.incomeTxId == t.id);

  /// El movimiento del otro lado de un vínculo (aunque esté fuera de la
  /// ventana cargada).
  Transaction? linked(int txId) {
    for (final t in _transactions) {
      if (t.id == txId) return t;
    }
    return _linked[txId];
  }

  /// Marca el gasto como pagado con dinero de esos ingresos (id → monto).
  Future<void> payWith(Transaction expense, Map<int, double> sources) async {
    if (expense.id == null) return;
    await DatabaseService.payWith(expense.id!, sources);
    await _reload();
  }

  /// Quita el origen del pago (el gasto sigue pagado).
  Future<void> clearSources(Transaction expense) async {
    if (expense.id == null) return;
    await DatabaseService.payWith(expense.id!, const {});
    await _reload();
  }

  // Se quita de memoria y se notifica ANTES de tocar la BD: un Dismissible
  // exige que el elemento desaparezca del árbol en el mismo frame del swipe;
  // si esperamos a la BD, Flutter lanza "A dismissed Dismissible widget is
  // still part of the tree".
  Future<void> delete(int id) async {
    _transactions.removeWhere((t) => t.id == id);
    notifyListeners();
    await DatabaseService.deleteTransaction(id);
    await _reload();
  }

  Future<void> deleteMany(List<int> ids) async {
    final idSet = ids.toSet();
    _transactions.removeWhere((t) => idSet.contains(t.id));
    notifyListeners();
    await DatabaseService.deleteTransactions(ids);
    await _reload();
  }

  /// Series recurrentes del año cargado, agrupadas por su group id. Las filas
  /// legadas sin group id se agrupan por sus campos comunes.
  List<RecurringGroup> get recurringGroups {
    final Map<String, List<Transaction>> map = {};
    for (final t in _yearTxs.where((t) => t.isRecurring)) {
      final key =
          t.recurringGroupId ??
          'legacy|${t.description}|${t.amount}|${t.isIncome}|'
              '${t.recurringType.name}|${t.category}';
      map.putIfAbsent(key, () => []).add(t);
    }
    final groups =
        map.values.map((txs) {
            txs.sort((a, b) => a.date.compareTo(b.date));
            return RecurringGroup(
              sample: txs.first,
              instances: txs,
              series: seriesOf(txs.first),
            );
          }).toList()
          ..sort(
            (a, b) => a.sample.description.toLowerCase().compareTo(
              b.sample.description.toLowerCase(),
            ),
          );
    return groups;
  }

  /// Elimina todas las instancias de una serie recurrente (todos los años).
  Future<void> deleteRecurringSeries(Transaction sample) async {
    await DatabaseService.deleteRecurringSeries(sample);
    await _reload();
  }

  /// Reemplaza todos los datos con un respaldo y recarga.
  Future<int> importBackup(Map<String, dynamic> data) async {
    final n = await DatabaseService.importAll(data);
    await _reload();
    return n;
  }
}
