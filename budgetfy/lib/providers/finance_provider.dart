import 'package:flutter/material.dart';
import '../models/recurring_series.dart';
import '../models/transaction.dart';
import '../services/database_service.dart';

class WeekData {
  final DateTime start;
  final DateTime end;
  final List<Transaction> transactions;

  const WeekData({
    required this.start,
    required this.end,
    required this.transactions,
  });

  double get income => transactions
      .where((t) => t.isIncome)
      .fold(0.0, (s, t) => s + t.amount);

  double get expenses => transactions
      .where((t) => !t.isIncome)
      .fold(0.0, (s, t) => s + t.amount);

  double get balance => income - expenses;
  bool get isEmpty => transactions.isEmpty;
}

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
  List<Transaction> _transactions = [];
  Map<String, RecurringSeries> _series = {};
  bool _isLoading = false;

  int get year => _year;
  bool get isLoading => _isLoading;
  List<Transaction> get transactions => List.unmodifiable(_transactions);
  RecurringSeries? seriesOf(Transaction t) =>
      t.recurringGroupId == null ? null : _series[t.recurringGroupId];

  double get totalIncome => _transactions
      .where((t) => t.isIncome)
      .fold(0.0, (s, t) => s + t.amount);

  double get totalExpenses => _transactions
      .where((t) => !t.isIncome)
      .fold(0.0, (s, t) => s + t.amount);

  double get yearBalance => totalIncome - totalExpenses;

  List<MonthData> get monthsData => List.generate(
    12,
    (i) => MonthData(
      month: i + 1,
      transactions: _transactions.where((t) => t.date.month == i + 1).toList(),
    ),
  );

  List<WeekData> get weeksData {
    final jan1 = DateTime(_year, 1, 1);
    final offset = jan1.weekday - 1;
    var weekStart = jan1.subtract(Duration(days: offset));
    final dec31 = DateTime(_year, 12, 31);
    final weeks = <WeekData>[];

    while (!weekStart.isAfter(dec31)) {
      final weekEnd = weekStart.add(const Duration(days: 6));
      final txs = _transactions.where((t) {
        final d = DateTime(t.date.year, t.date.month, t.date.day);
        return !d.isBefore(weekStart) && !d.isAfter(weekEnd);
      }).toList();
      weeks.add(WeekData(start: weekStart, end: weekEnd, transactions: txs));
      weekStart = weekStart.add(const Duration(days: 7));
    }
    return weeks;
  }

  MonthData getMonthData(int month) => MonthData(
    month: month,
    transactions: _transactions
        .where((t) => t.date.month == month)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date)),
  );

  /// Carga el año, generando antes las repeticiones de las series
  /// recurrentes que aún no existan para ese año.
  Future<void> loadYear(int year) async {
    _isLoading = true;
    _year = year;
    notifyListeners();
    List<Transaction> loaded;
    Map<String, RecurringSeries> series;
    try {
      await DatabaseService.ensureRecurringForYear(year);
      loaded = List<Transaction>.from(await DatabaseService.getByYear(year));
      series = {for (final s in await DatabaseService.getAllSeries()) s.id: s};
    } catch (e) {
      debugPrint('loadYear($year) falló: $e');
      loaded = [];
      series = {};
    }
    // Si el usuario cambió de año mientras cargaba, descartar este resultado.
    if (year != _year) return;
    _transactions = loaded;
    _series = series;
    _isLoading = false;
    notifyListeners();
  }

  /// Agrega un movimiento. Si es recurrente crea su serie; [until] es el
  /// último día en que se repite (null = sin fin).
  Future<void> add(Transaction t, {DateTime? until}) async {
    if (t.isRecurring) {
      final id = DatabaseService.newRecurringGroupId();
      await DatabaseService.createSeries(
        RecurringSeries.fromTemplate(id, t, endDate: until),
      );
    } else {
      await DatabaseService.insertTransaction(t);
    }
    await loadYear(_year);
  }

  Future<void> update(Transaction t) async {
    await DatabaseService.updateTransaction(t);
    await loadYear(_year);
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
    await loadYear(_year);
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
    await loadYear(_year);
  }

  /// Marca pagado/pendiente. Se refleja al instante en memoria.
  Future<void> setPaid(Transaction t, bool paid) async {
    if (t.id == null) return;
    final i = _transactions.indexWhere((x) => x.id == t.id);
    if (i >= 0) {
      _transactions[i] = _transactions[i].copyWith(isPaid: paid);
    }
    notifyListeners();
    await DatabaseService.setPaid(t.id!, paid);
    notifyListeners();
  }

  // Se quita de memoria y se notifica ANTES de tocar la BD: un Dismissible
  // exige que el elemento desaparezca del árbol en el mismo frame del swipe;
  // si esperamos a la BD, Flutter lanza "A dismissed Dismissible widget is
  // still part of the tree".
  Future<void> delete(int id) async {
    _transactions.removeWhere((t) => t.id == id);
    notifyListeners();
    await DatabaseService.deleteTransaction(id);
    await loadYear(_year);
  }

  Future<void> deleteMany(List<int> ids) async {
    final idSet = ids.toSet();
    _transactions.removeWhere((t) => idSet.contains(t.id));
    notifyListeners();
    await DatabaseService.deleteTransactions(ids);
    await loadYear(_year);
  }

  /// Series recurrentes del año cargado, agrupadas por su group id. Las filas
  /// legadas sin group id se agrupan por sus campos comunes.
  List<RecurringGroup> get recurringGroups {
    final Map<String, List<Transaction>> map = {};
    for (final t in _transactions.where((t) => t.isRecurring)) {
      final key = t.recurringGroupId ??
          'legacy|${t.description}|${t.amount}|${t.isIncome}|'
              '${t.recurringType.name}|${t.category}';
      map.putIfAbsent(key, () => []).add(t);
    }
    final groups = map.values
        .map((txs) {
          txs.sort((a, b) => a.date.compareTo(b.date));
          return RecurringGroup(
            sample: txs.first,
            instances: txs,
            series: seriesOf(txs.first),
          );
        })
        .toList()
      ..sort((a, b) => a.sample.description
          .toLowerCase()
          .compareTo(b.sample.description.toLowerCase()));
    return groups;
  }

  /// Elimina todas las instancias de una serie recurrente (todos los años).
  Future<void> deleteRecurringSeries(Transaction sample) async {
    await DatabaseService.deleteRecurringSeries(sample);
    await loadYear(_year);
  }

  /// Reemplaza todos los datos con un respaldo y recarga.
  Future<int> importBackup(Map<String, dynamic> data) async {
    final n = await DatabaseService.importAll(data);
    await loadYear(_year);
    return n;
  }
}
