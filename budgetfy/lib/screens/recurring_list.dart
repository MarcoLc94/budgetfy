import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../core/app_strings.dart';
import '../core/app_theme.dart';
import '../core/period.dart';
import '../models/transaction.dart';
import '../providers/finance_provider.dart';
import '../providers/settings_provider.dart';
import '../services/recurrence.dart';
import '../widgets/common/add_transaction_sheet.dart';
import '../widgets/common/paid_chip.dart';

/// Lista de series recurrentes del año cargado. Permite eliminar una serie
/// completa (todas sus instancias) de un solo paso.
class RecurringList extends StatelessWidget {
  const RecurringList({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    return Consumer<FinanceProvider>(
      builder: (context, finance, _) {
        final groups = finance.recurringGroups;

        return Scaffold(
          backgroundColor: AppColors.darkBg,
          appBar: AppBar(
            backgroundColor: AppColors.darkBg,
            leading: IconButton(
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                color: AppColors.textPrimary,
              ),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(
              '${s.recurring} ${finance.year}',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ),
          body:
              groups.isEmpty
                  ? _buildEmpty(s)
                  : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: groups.length,
                    itemBuilder:
                        (context, i) => _RecurringCard(
                          group: groups[i],
                          onDetails:
                              () => _SeriesDetails.show(
                                context,
                                groups[i],
                                onDelete:
                                    () => _confirmAndDelete(
                                      context,
                                      finance,
                                      groups[i],
                                    ),
                              ),
                          onDelete:
                              () => _confirmAndDelete(
                                context,
                                finance,
                                groups[i],
                              ),
                        ),
                  ),
        );
      },
    );
  }

  Widget _buildEmpty(Strings s) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.repeat_rounded, size: 52, color: AppColors.divider),
          const SizedBox(height: 12),
          Text(
            s.noRecurring,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
          ),
          const SizedBox(height: 4),
          Text(
            s.recurringHint,
            style: TextStyle(color: AppColors.divider, fontSize: 12),
          ),
        ],
      ),
    );
  }

  /// Devuelve true si se eliminó.
  static Future<bool> _confirmAndDelete(
    BuildContext context,
    FinanceProvider finance,
    RecurringGroup group,
  ) async {
    final s = context.read<SettingsProvider>().strings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: AppColors.cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              s.deleteSeriesTitle,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 18),
            ),
            content: Text(
              s.deleteSeriesBody(group.sample.description, group.count),
              style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(
                  s.cancel,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(
                  s.deleteEverything,
                  style: TextStyle(
                    color: AppColors.expenseRed,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
    );

    if (confirmed == true) {
      await finance.deleteRecurringSeries(group.sample);
      return true;
    }
    return false;
  }
}

// ─── Recurring series card ────────────────────────────────────────────────────

/// Card compacta: nombre, monto y frecuencia. El resto de la información
/// está en "Ver detalles" (botón ⋮ o tocando la card).
class _RecurringCard extends StatelessWidget {
  final RecurringGroup group;
  final VoidCallback onDetails;
  final VoidCallback onDelete;

  const _RecurringCard({
    required this.group,
    required this.onDetails,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    final t = group.sample;
    final color = t.isIncome ? AppColors.incomeGreen : AppColors.expenseRed;
    final next = _nextPayments(group, 1);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: color.withValues(alpha: 0.18)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onDetails,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.repeat_rounded, color: color, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${t.isIncome ? '+' : '-'}${fmt.format(t.amount)}',
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        next.isEmpty
                            ? s.frequencyLabel(t)
                            : '${s.frequencyLabel(t)} · ${s.nextPayment}: '
                                '${_shortDate(s, next.first)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  color: AppColors.cardBg,
                  icon: Icon(Icons.more_vert, color: AppColors.textSecondary),
                  onSelected: (v) => v == 'details' ? onDetails() : onDelete(),
                  itemBuilder:
                      (_) => [
                        PopupMenuItem(
                          value: 'details',
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline,
                                size: 18,
                                color: AppColors.textSecondary,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                s.viewDetails,
                                style: TextStyle(color: AppColors.textPrimary),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: AppColors.expenseRed,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                s.deleteSeries,
                                style: TextStyle(color: AppColors.expenseRed),
                              ),
                            ],
                          ),
                        ),
                      ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _shortDate(Strings s, DateTime d) =>
    '${d.day} ${s.monthsShort[d.month - 1].toLowerCase()}'
    '${d.year != DateTime.now().year ? ' ${d.year}' : ''}';

/// Próximos [n] pagos desde hoy. Con la plantilla de la serie se calculan
/// aunque caigan en años que aún no se han cargado.
List<DateTime> _nextPayments(RecurringGroup g, int n) {
  final today = dayOf(DateTime.now());
  final series = g.series;
  if (series != null) {
    return occurrencesBetween(
      series,
      today,
      DateTime(today.year + 2, today.month, today.day),
    ).take(n).toList();
  }
  return g.instances
      .map((t) => dayOf(t.date))
      .where((d) => !d.isBefore(today))
      .take(n)
      .toList();
}

// ─── Series details ──────────────────────────────────────────────────────────

class _SeriesDetails extends StatelessWidget {
  final RecurringGroup group;
  final Future<bool> Function() onDelete;

  const _SeriesDetails({required this.group, required this.onDelete});

  static Future<void> show(
    BuildContext context,
    RecurringGroup group, {
    required Future<bool> Function() onDelete,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SeriesDetails(group: group, onDelete: onDelete),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final finance = context.watch<FinanceProvider>();
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    final t = group.sample;
    final series = group.series;
    final color = t.isIncome ? AppColors.incomeGreen : AppColors.expenseRed;
    final today = dayOf(DateTime.now());

    // Datos del año cargado, en vivo (p. ej. al marcar un pago como pagado).
    final yearTxs =
        finance.transactions
            .where(
              (x) =>
                  x.date.year == finance.year &&
                  (t.recurringGroupId != null
                      ? x.recurringGroupId == t.recurringGroupId
                      : group.instances.any((i) => i.id == x.id)),
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final total = yearTxs.fold(0.0, (a, x) => a + x.amount);
    final paid = yearTxs.where((x) => x.isPaid).toList();
    final paidAmount = paid.fold(0.0, (a, x) => a + x.amount);
    final pendingAmount = total - paidAmount;

    final upcoming = _nextPayments(group, 5);
    // Para editar: el próximo pago cargado (o el último si ya pasaron).
    final editable = yearTxs.where((x) => !dayOf(x.date).isBefore(today));
    final toEdit =
        editable.isNotEmpty
            ? editable.first
            : (yearTxs.isNotEmpty ? yearTxs.last : null);

    Widget row(String label, String value, {Color? valueColor}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: valueColor ?? AppColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    Widget section(String title) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: AppColors.textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
        ),
      ),
    );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder:
          (context, controller) => Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceBg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
            ),
            child: ListView(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.divider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  t.description,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${t.isIncome ? '+' : '-'}${fmt.format(t.amount)}',
                  style: TextStyle(
                    color: color,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '${t.isIncome ? s.incomeSingular : s.expenseSingular} · '
                  '${s.categoryLabel(t.category)}',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),

                // Próximo pago destacado
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: color.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.event_available_rounded, color: color),
                      const SizedBox(width: 10),
                      Expanded(
                        child:
                            upcoming.isEmpty
                                ? Text(
                                  s.noUpcoming,
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                  ),
                                )
                                : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.nextPayment,
                                      style: TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                    Text(
                                      '${s.daysFull[upcoming.first.weekday - 1]} '
                                      '${s.longDate(upcoming.first)}',
                                      style: TextStyle(
                                        color: AppColors.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      s.inDays(
                                        daysBetween(today, upcoming.first),
                                      ),
                                      style: TextStyle(
                                        color: color,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                      ),
                    ],
                  ),
                ),

                section(s.frequency),
                row(s.frequency, s.frequencyLabel(t)),
                if (series != null) ...[
                  row(s.startsOn, s.longDate(series.startDate)),
                  row(
                    s.endsOn,
                    series.endDate == null
                        ? s.noEnd
                        : s.longDate(series.endDate!),
                  ),
                  if (supportsPayAdjust(series.type)) ...[
                    row(s.payEarly, s.daysBeforeLabel(series.payOffsetDays)),
                    row(
                      s.weekendRule,
                      series.adjustWeekend ? s.weekendFriday : s.weekendExact,
                    ),
                  ],
                ],

                section(s.thisYearLabel(finance.year)),
                row(s.paymentsLabel, '${yearTxs.length}'),
                row(s.total, fmt.format(total)),
                row(
                  s.paidLabel(t.isIncome),
                  '${paid.length} · ${fmt.format(paidAmount)}',
                  valueColor: AppColors.incomeGreen,
                ),
                row(
                  s.pendingLabel(t.isIncome),
                  '${yearTxs.length - paid.length} · ${fmt.format(pendingAmount)}',
                  valueColor:
                      pendingAmount > 0 ? const Color(0xFFFFB347) : null,
                ),

                section(s.upcomingPayments),
                if (upcoming.isEmpty)
                  Text(
                    s.noUpcoming,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                for (final d in upcoming)
                  _UpcomingRow(
                    date: d,
                    s: s,
                    // Si ese pago ya está cargado, se puede marcar desde aquí.
                    transaction:
                        yearTxs.where((x) => dayOf(x.date) == d).firstOrNull,
                  ),

                const SizedBox(height: 20),
                if (toEdit != null)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(s.editFromNext),
                      onPressed: () {
                        // El contexto de esta hoja deja de existir al
                        // cerrarla: se abre la edición desde el Navigator.
                        final navigator = Navigator.of(context);
                        navigator.pop();
                        AddTransactionSheet.show(
                          navigator.context,
                          finance,
                          initialTransaction: toEdit,
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    icon: Icon(
                      Icons.delete_outline,
                      color: AppColors.expenseRed,
                      size: 18,
                    ),
                    label: Text(
                      s.deleteSeries,
                      style: TextStyle(color: AppColors.expenseRed),
                    ),
                    onPressed: () async {
                      final navigator = Navigator.of(context);
                      if (await onDelete()) navigator.pop();
                    },
                  ),
                ),
              ],
            ),
          ),
    );
  }
}

class _UpcomingRow extends StatelessWidget {
  final DateTime date;
  final Strings s;
  final Transaction? transaction;

  const _UpcomingRow({
    required this.date,
    required this.s,
    required this.transaction,
  });

  @override
  Widget build(BuildContext context) {
    final today = dayOf(DateTime.now());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(
            Icons.circle,
            size: 6,
            color: AppColors.textSecondary.withValues(alpha: 0.6),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${s.daysShort[date.weekday - 1]} ${_shortDate(s, date)}',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                ),
                Text(
                  s.inDays(daysBetween(today, date)),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          if (transaction != null) ...[
            const SizedBox(width: 8),
            PaidChip(transaction: transaction!),
          ],
        ],
      ),
    );
  }
}
