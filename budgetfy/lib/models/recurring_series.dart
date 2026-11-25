import 'transaction.dart';

/// Plantilla de un movimiento recurrente. Las instancias (filas en
/// `transactions`) se generan por año conforme se necesitan, así la serie
/// funciona para cualquier año sin crear miles de filas por adelantado.
class RecurringSeries {
  final String id;
  final String description;
  final double amount;
  final bool isIncome;
  final String category;
  final RecurringType type;
  final int intervalDays;
  final DateTime startDate;

  /// Último día en que puede ocurrir; `null` = sin fin.
  final DateTime? endDate;

  /// Días de anticipo del pago respecto a la fecha nominal (0 = ese día).
  final int payOffsetDays;

  /// Si cae en sábado/domingo, se paga el viernes anterior.
  final bool adjustWeekend;

  const RecurringSeries({
    required this.id,
    required this.description,
    required this.amount,
    required this.isIncome,
    required this.category,
    required this.type,
    required this.intervalDays,
    required this.startDate,
    this.endDate,
    this.payOffsetDays = 0,
    this.adjustWeekend = false,
  });

  factory RecurringSeries.fromTemplate(
    String id,
    Transaction t, {
    DateTime? endDate,
    int payOffsetDays = 0,
    bool adjustWeekend = false,
  }) => RecurringSeries(
    id: id,
    description: t.description,
    amount: t.amount,
    isIncome: t.isIncome,
    category: t.category,
    type: t.recurringType,
    intervalDays: t.recurringIntervalDays,
    startDate: DateTime(t.date.year, t.date.month, t.date.day),
    endDate:
        endDate == null
            ? null
            : DateTime(endDate.year, endDate.month, endDate.day),
    payOffsetDays: payOffsetDays,
    adjustWeekend: adjustWeekend,
  );

  Transaction instanceAt(DateTime date) => Transaction(
    description: description,
    amount: amount,
    isIncome: isIncome,
    date: date,
    category: category,
    isRecurring: true,
    recurringType: type,
    recurringIntervalDays: intervalDays,
    recurringGroupId: id,
    isPaid: defaultPaidFor(date),
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'description': description,
    'amount': amount,
    'is_income': isIncome ? 1 : 0,
    'category': category,
    'recurring_type': type.name,
    'recurring_interval': intervalDays,
    'start_date': startDate.toIso8601String(),
    'end_date': endDate?.toIso8601String(),
    'pay_offset': payOffsetDays,
    'adjust_weekend': adjustWeekend ? 1 : 0,
  };

  factory RecurringSeries.fromMap(Map<String, dynamic> m) => RecurringSeries(
    id: m['id'] as String,
    description: m['description'] as String,
    amount: (m['amount'] as num).toDouble(),
    isIncome: m['is_income'] == 1,
    category: m['category'] as String? ?? 'General',
    type: RecurringType.values.firstWhere(
      (e) => e.name == m['recurring_type'],
      orElse: () => RecurringType.monthly,
    ),
    intervalDays: (m['recurring_interval'] as int?) ?? 7,
    startDate: DateTime.parse(m['start_date'] as String),
    endDate:
        m['end_date'] == null ? null : DateTime.parse(m['end_date'] as String),
    payOffsetDays: (m['pay_offset'] as int?) ?? 0,
    adjustWeekend: (m['adjust_weekend'] as int? ?? 0) == 1,
  );

  RecurringSeries copyWith({
    String? description,
    double? amount,
    bool? isIncome,
    String? category,
    DateTime? endDate,
    bool clearEndDate = false,
  }) => RecurringSeries(
    id: id,
    description: description ?? this.description,
    amount: amount ?? this.amount,
    isIncome: isIncome ?? this.isIncome,
    category: category ?? this.category,
    type: type,
    intervalDays: intervalDays,
    startDate: startDate,
    endDate: clearEndDate ? null : (endDate ?? this.endDate),
    payOffsetDays: payOffsetDays,
    adjustWeekend: adjustWeekend,
  );
}
