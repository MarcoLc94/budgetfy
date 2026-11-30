/// "La deuda [expenseTxId] se pagó con [amount] del ingreso [incomeTxId]".
/// Un gasto puede pagarse con varios ingresos y un ingreso puede cubrir
/// varios gastos. No cambia los totales: solo dice qué dinero pagó qué.
class PaymentAllocation {
  final int? id;
  final int expenseTxId;
  final int incomeTxId;
  final double amount;
  final DateTime createdAt;

  const PaymentAllocation({
    this.id,
    required this.expenseTxId,
    required this.incomeTxId,
    required this.amount,
    required this.createdAt,
  });

  factory PaymentAllocation.fromMap(Map<String, dynamic> m) =>
      PaymentAllocation(
        id: m['id'] as int?,
        expenseTxId: m['expense_tx_id'] as int,
        incomeTxId: m['income_tx_id'] as int,
        amount: (m['amount'] as num).toDouble(),
        createdAt: DateTime.parse(m['created_at'] as String),
      );
}

/// Ingreso ya recibido con dinero aún libre para pagar.
class IncomeSource {
  final int txId;
  final String description;
  final DateTime date;
  final double amount;
  final double used;

  const IncomeSource({
    required this.txId,
    required this.description,
    required this.date,
    required this.amount,
    required this.used,
  });

  double get remaining => amount - used > 0 ? amount - used : 0;
}
