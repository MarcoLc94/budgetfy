import '../models/transaction.dart';

/// Estado del personaje según cómo va el periodo.
enum AvatarMood {
  /// Sin ingresos ni gastos registrados.
  quiet,

  /// Gasta más de lo que entra.
  struggling,

  /// Gasta casi todo lo que entra (más del 90 %).
  tight,

  /// Le queda un margen razonable.
  steady,

  /// Le sobra bastante (gasta el 70 % o menos).
  thriving,
}

/// Resumen financiero de un periodo, la base del estado del personaje.
class PeriodSummary {
  final double income;
  final double expenses;

  /// Lo que falta pagar (descontando abonos).
  final double toPay;

  /// Lo que falta cobrar.
  final double toCollect;

  /// Ahorro separado (concepto Ahorro).
  final double savings;

  /// Categoría con más gasto y su monto (null si no hubo gastos).
  final String? topCategory;
  final double topCategoryAmount;

  /// Saldo con que inició el periodo (lo que traía de antes).
  final double opening;

  /// Gastos del periodo: cuántos hay, cuántos ya se pagaron y cuántos
  /// pendientes ya pasaron de su fecha.
  final int expenseCount;
  final int paidCount;
  final int overdueCount;

  const PeriodSummary({
    this.opening = 0,
    this.expenseCount = 0,
    this.paidCount = 0,
    this.overdueCount = 0,
    required this.income,
    required this.expenses,
    required this.toPay,
    required this.toCollect,
    required this.savings,
    this.topCategory,
    this.topCategoryAmount = 0,
  });

  double get balance => income - expenses;

  /// Con lo que traía de antes.
  double get finalBalance => opening + balance;

  /// Parte de los ingresos que se va en gastos (0..∞); null sin ingresos.
  double? get spentRatio => income > 0 ? expenses / income : null;

  AvatarMood get mood {
    if (income <= 0 && expenses <= 0) return AvatarMood.quiet;
    // Gasta más de lo que entra y ni con lo de antes le alcanza.
    if (finalBalance < 0) return AvatarMood.struggling;
    // Gasta más de lo que entra pero lo cubre con lo que traía.
    if (balance < 0) return AvatarMood.tight;
    final r = spentRatio ?? 0;
    if (r > 0.9) return AvatarMood.tight;
    if (r > 0.7) return AvatarMood.steady;
    return AvatarMood.thriving;
  }

  /// [pending] da lo que falta pagar/cobrar de cada movimiento (así se
  /// respetan los abonos parciales).
  factory PeriodSummary.of(
    Iterable<Transaction> txs, {
    required double Function(Transaction) pending,
    double opening = 0,
    DateTime? today,
  }) {
    var income = 0.0, expenses = 0.0, toPay = 0.0, toCollect = 0.0;
    var savings = 0.0;
    var count = 0, paid = 0, overdue = 0;
    final now = today ?? DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    final byCategory = <String, double>{};
    for (final t in txs) {
      if (t.isIncome) {
        income += t.amount;
        toCollect += pending(t);
      } else {
        expenses += t.amount;
        toPay += pending(t);
        count++;
        if (t.isPaid) {
          paid++;
        } else if (t.date.isBefore(day)) {
          overdue++;
        }
        if (t.category == kSavingsCategory) {
          savings += t.amount;
        } else {
          byCategory[t.category] = (byCategory[t.category] ?? 0) + t.amount;
        }
      }
    }
    String? top;
    var topAmount = 0.0;
    byCategory.forEach((c, v) {
      if (v > topAmount) {
        top = c;
        topAmount = v;
      }
    });
    return PeriodSummary(
      income: income,
      expenses: expenses,
      toPay: toPay,
      toCollect: toCollect,
      savings: savings,
      topCategory: top,
      topCategoryAmount: topAmount,
      opening: opening,
      expenseCount: count,
      paidCount: paid,
      overdueCount: overdue,
    );
  }
}
