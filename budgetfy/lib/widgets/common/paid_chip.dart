import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../models/transaction.dart';
import '../../providers/finance_provider.dart';
import '../../providers/settings_provider.dart';
import 'pay_source_sheet.dart';

/// Color con que se dibuja un movimiento:
/// - gasto saldado con dinero de un ingreso → azul;
/// - ingreso del que ya se tomó dinero → cian;
/// - si no, verde (ingreso) o rojo (gasto).
Color txColor(Transaction t, FinanceProvider finance) {
  if (finance.isSettled(t)) return AppColors.settledBlue;
  if (finance.isPartlyUsed(t)) return AppColors.partialCyan;
  return t.isIncome ? AppColors.incomeGreen : AppColors.expenseRed;
}

/// Chip de estado del movimiento. Al tocarlo alterna pagado/pendiente (o
/// recibido/por recibir), igual que siempre. Elegir con qué se pagó es
/// opcional: tras marcar un gasto como pagado aparece un aviso con
/// "¿Con qué?" que se puede ignorar.
class PaidChip extends StatelessWidget {
  final Transaction transaction;
  final bool enabled;

  const PaidChip({super.key, required this.transaction, this.enabled = true});

  Future<void> _toggle(BuildContext context) async {
    final t = transaction;
    final finance = context.read<FinanceProvider>();
    final s = context.read<SettingsProvider>().strings;
    final messenger = ScaffoldMessenger.maybeOf(context);
    // La fila puede desaparecer antes de tocar el aviso: el Navigator sigue.
    final navigator = Navigator.of(context);

    // Un ingreso que ya pagó cosas: confirmar antes de quitarle "recibido".
    if (t.isIncome && t.isPaid && finance.isPartlyUsed(t)) {
      final n = finance.paidWith(t).length;
      final ok = await showDialog<bool>(
        context: context,
        builder:
            (ctx) => AlertDialog(
              backgroundColor: AppColors.surfaceBg,
              title: Text(
                s.unreceiveTitle,
                style: TextStyle(color: AppColors.textPrimary),
              ),
              content: Text(
                s.unreceiveBody(n),
                style: TextStyle(color: AppColors.textSecondary),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(s.cancel),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(s.confirm),
                ),
              ],
            ),
      );
      if (ok != true) return;
    }

    final nowPaid = !t.isPaid;
    await finance.setPaid(t, nowPaid);
    if (!nowPaid || t.isIncome || messenger == null) return;
    // Ofrecer (sin obligar) elegir el ingreso con que se pagó.
    if (!await hasIncomeSources()) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text(s.paidSnack(t.description)),
          action: SnackBarAction(
            label: s.chooseSource,
            onPressed: () {
              if (navigator.mounted) {
                showPaySourceSheet(navigator.context, t.copyWith(isPaid: true));
              }
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final finance = context.watch<FinanceProvider>();
    final t = transaction;
    final paid = t.isPaid;

    final (String label, Color color, IconData icon) =
        !paid && finance.isPartlyPaid(t)
            ? (
              s.partlyPaidLabel,
              AppColors.settledBlue,
              Icons.pie_chart_outline_rounded,
            )
            : !paid
            ? (
              s.pendingLabel(t.isIncome),
              const Color(0xFFFFB347),
              Icons.schedule_rounded,
            )
            : finance.isSettled(t)
            ? (s.settledLabel, AppColors.settledBlue, Icons.verified_rounded)
            : finance.isPartlyUsed(t)
            ? (
              finance.remainingOf(t) > 0.004 ? s.partialLabel : s.usedUpLabel,
              AppColors.partialCyan,
              Icons.pie_chart_outline_rounded,
            )
            : (
              s.paidLabel(t.isIncome),
              AppColors.incomeGreen,
              Icons.check_rounded,
            );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled && t.id != null ? () => _toggle(context) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 10, color: color),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
