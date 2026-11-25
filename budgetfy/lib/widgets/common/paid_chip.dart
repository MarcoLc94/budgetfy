import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../models/transaction.dart';
import '../../providers/finance_provider.dart';
import '../../providers/settings_provider.dart';

/// Chip "Pagado / Pendiente" (o "Recibido / Por recibir"). Al tocarlo
/// alterna el estado del movimiento.
class PaidChip extends StatelessWidget {
  final Transaction transaction;
  final bool enabled;

  const PaidChip({super.key, required this.transaction, this.enabled = true});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final paid = transaction.isPaid;
    final color = paid ? AppColors.incomeGreen : const Color(0xFFFFB347);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap:
          enabled && transaction.id != null
              ? () =>
                  context.read<FinanceProvider>().setPaid(transaction, !paid)
              : null,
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
            Icon(
              paid ? Icons.check_rounded : Icons.schedule_rounded,
              size: 10,
              color: color,
            ),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                paid
                    ? s.paidLabel(transaction.isIncome)
                    : s.pendingLabel(transaction.isIncome),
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
