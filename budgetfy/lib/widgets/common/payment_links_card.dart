import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../models/transaction.dart';
import '../../providers/finance_provider.dart';
import '../../providers/settings_provider.dart';
import 'pay_source_sheet.dart';

/// En el detalle de un movimiento:
/// - gasto pagado: con qué ingresos se pagó (o botón para elegirlo);
/// - ingreso: qué pagó, cuándo y cuánto le queda.
class PaymentLinksCard extends StatelessWidget {
  final Transaction transaction;
  const PaymentLinksCard({super.key, required this.transaction});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final finance = context.watch<FinanceProvider>();
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    // Estado actual (el chip pudo cambiarlo mientras la hoja estaba abierta).
    final t = finance.linked(transaction.id ?? -1) ?? transaction;
    if (t.id == null) return const SizedBox.shrink();
    // Un ingreso por recibir aún no puede haber pagado nada.
    if (t.isIncome && !t.isPaid) return const SizedBox.shrink();

    String when(DateTime d) =>
        '${d.day} ${s.monthsShort[d.month - 1]} ${d.year}';

    Widget row(String title, String amount, Color color) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            amount,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );

    Widget box(Color color, List<Widget> children) => Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );

    Widget title(String text, Color color) => Text(
      text.toUpperCase(),
      style: TextStyle(
        color: color,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
      ),
    );

    if (!t.isIncome) {
      final sources = finance.sourcesOf(t);
      if (sources.isEmpty) {
        return Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextButton.icon(
              onPressed: () => showPaySourceSheet(context, t),
              icon: const Icon(Icons.account_balance_wallet_outlined, size: 18),
              label: Text(t.isPaid ? s.chooseSourceLong : s.payFromIncome),
            ),
          ),
        );
      }
      final color = AppColors.settledBlue;
      return box(color, [
        title(t.isPaid ? s.paidWithTitle : s.partPaidTitle, color),
        const SizedBox(height: 4),
        for (final a in sources)
          row(
            '${finance.linked(a.incomeTxId)?.description ?? '—'} · '
            '${finance.linked(a.incomeTxId) == null ? '' : when(finance.linked(a.incomeTxId)!.date)}',
            fmt.format(a.amount),
            color,
          ),
        if (!t.isPaid)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              s.debtRemaining(fmt.format(finance.pendingAmount(t))),
              style: const TextStyle(
                color: Colors.orangeAccent,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        Wrap(
          spacing: 4,
          children: [
            TextButton(
              onPressed: () => showPaySourceSheet(context, t),
              child: Text(s.chooseSourceLong),
            ),
            TextButton(
              onPressed: () => finance.clearSources(t),
              child: Text(
                s.removeSource,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
      ]);
    }

    final paid = finance.paidWith(t);
    if (paid.isEmpty) return const SizedBox.shrink();
    final color = AppColors.partialCyan;
    final remaining = finance.remainingOf(t);
    return box(color, [
      title(s.usedForTitle, color),
      const SizedBox(height: 4),
      for (final a in paid)
        row(
          '${finance.linked(a.expenseTxId)?.description ?? '—'} · '
              '${s.linkedOn(when(a.createdAt))}',
          '-${fmt.format(a.amount)}',
          color,
        ),
      Divider(color: color.withValues(alpha: 0.3), height: 12),
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          remaining > 0.004
              ? s.remainingOfIncome(fmt.format(remaining))
              : s.usedUpLabel,
          style: TextStyle(color: color, fontWeight: FontWeight.w800),
        ),
      ),
    ]);
  }
}
