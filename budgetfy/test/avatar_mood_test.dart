import 'package:budgetfy/avatar/avatar_mood.dart';
import 'package:budgetfy/core/app_strings.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/screens/avatar_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

final today = DateTime(2026, 12, 10);

Transaction tx(
  double amount, {
  bool income = false,
  bool paid = true,
  int day = 5,
  String cat = 'Comida',
}) => Transaction(
  description: 'x',
  amount: amount,
  isIncome: income,
  date: DateTime(2026, 12, day),
  category: cat,
  isPaid: paid,
);

PeriodSummary sum(List<Transaction> txs, {double opening = 0}) =>
    PeriodSummary.of(
      txs,
      pending: (t) => t.isPaid ? 0 : t.amount,
      opening: opening,
      today: today,
    );

void main() {
  test('estados según cuánto de lo que entra se gasta', () {
    expect(sum([]).mood, AvatarMood.quiet);
    expect(sum([tx(1000, income: true), tx(500)]).mood, AvatarMood.thriving);
    expect(sum([tx(1000, income: true), tx(800)]).mood, AvatarMood.steady);
    expect(sum([tx(1000, income: true), tx(950)]).mood, AvatarMood.tight);
    expect(sum([tx(1000, income: true), tx(1200)]).mood, AvatarMood.struggling);
    // Gasta de más pero lo cubre con lo que traía: al límite, no en apuros.
    expect(
      sum([tx(1000, income: true), tx(1200)], opening: 500).mood,
      AvatarMood.tight,
    );
  });

  test('pagos hechos, vencidos y mayor gasto (sin contar ahorro)', () {
    final s = sum([
      tx(5000, income: true),
      tx(1500, cat: 'Vivienda'),
      tx(300, paid: false, day: 2), // vencido
      tx(200, paid: false, day: 20), // aún no vence
      tx(2000, cat: kSavingsCategory),
    ]);
    expect((s.expenseCount, s.paidCount, s.overdueCount), (4, 2, 1));
    expect(s.topCategory, 'Vivienda');
    expect(s.savings, 2000);
    expect(s.toPay, 500);
  });

  test('hazañas: suman (✓) y restan (⚠)', () {
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    final feats = featsFor(
      sum([
        tx(5000, income: true),
        tx(1000),
        tx(300, paid: false, day: 2),
      ], opening: 1200),
      Strings.es,
      fmt,
    );
    final texts = feats.map((f) => '${f.good ? '✓' : '⚠'} ${f.text}').toList();
    expect(
      texts,
      contains('✓ Iniciaste el periodo con un saldo a favor de \$1,200.00.'),
    );
    expect(texts, contains('✓ Tienes más ingresos que gastos.'));
    expect(texts, contains('✓ Ya pagaste 1 de 2 pagos.'));
    expect(texts, contains('⚠ Tienes 1 pago vencido.'));
    expect(
      texts,
      contains('✓ Te quedan \$4,900.00 para el resto del periodo.'),
    );
  });
}
