import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../core/app_strings.dart';
import '../core/app_theme.dart';
import '../core/period.dart';
import '../models/transaction.dart';
import '../providers/finance_provider.dart';
import '../providers/settings_provider.dart';
import '../services/database_service.dart';
import '../widgets/common/add_transaction_sheet.dart';
import '../widgets/common/paid_chip.dart';
import 'day_detail.dart';

/// Ingresos vs gastos en un rango de fechas libre (p. ej. del 25 de nov a la
/// siguiente quincena), con saldo acumulado día a día para ver cuánto dinero
/// quedará o faltará y en qué momento se llega al punto más bajo.
class PeriodDetail extends StatefulWidget {
  /// Periodo a mostrar (p. ej. el que se ve en el dashboard). Si es null se
  /// usa el rango personalizado guardado. Con [initial], cambiar las fechas
  /// aquí no modifica el personalizado del dashboard.
  final Period? initial;

  /// Título de la pantalla (por defecto «Periodo personalizado»).
  final String? title;

  const PeriodDetail({super.key, this.initial, this.title});

  @override
  State<PeriodDetail> createState() => _PeriodDetailState();
}

class _PeriodDetailState extends State<PeriodDetail> {
  late DateTime _start;
  late DateTime _end;
  bool _carry = false;
  double _carryAmount = 0;
  double _carryReal = 0;

  /// Balance real (solo pagado/recibido) o esperado (todo).
  bool _real = false;
  List<Transaction> _txs = [];
  bool _loading = true;
  late final FinanceProvider _finance;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    final today = _day(DateTime.now());
    _start = today;
    _end = today.add(const Duration(days: 14));
    _finance = context.read<FinanceProvider>();
    // Si se agrega/edita/borra algo (aquí o en otra pantalla), recalcular.
    _finance.addListener(_reload);
    _restoreAndLoad();
  }

  @override
  void dispose() {
    _finance.removeListener(_reload);
    super.dispose();
  }

  Future<void> _restoreAndLoad() async {
    final settings = context.read<SettingsProvider>();
    final saved = widget.initial ?? settings.customRange;
    if (saved != null) {
      _start = saved.start;
      _end = saved.end;
    }
    _carry = settings.periodCarry;
    _real = settings.periodReal;
    await _reload();
  }

  /// El rango se comparte con el periodo "Personalizado" del dashboard.
  Future<void> _persist() async {
    final settings = context.read<SettingsProvider>();
    if (widget.initial == null) {
      await settings.setCustomRange(Period(_start, _end));
    }
    await settings.setPeriodCarry(_carry);
  }

  Future<void> _reload() async {
    final start = _start;
    final end = _end;
    // Las series recurrentes se generan por año: asegurar los años del rango.
    await DatabaseService.ensureRecurringForRange(start, end);
    final txs = await DatabaseService.getByRange(start, end);
    final carry = await DatabaseService.balanceBefore(start);
    final carryReal = await DatabaseService.balanceBefore(
      start,
      paidOnly: true,
    );
    if (!mounted || start != _start || end != _end) return;
    setState(() {
      _txs = txs;
      _carryAmount = carry;
      _carryReal = carryReal;
      _loading = false;
    });
  }

  void _setRange(DateTime start, DateTime end) {
    setState(() {
      _start = _day(start);
      _end = _day(end);
      _loading = true;
    });
    _persist();
    _reload();
  }

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: DateTimeRange(start: _start, end: _end),
      builder:
          (context, child) => Theme(
            data: Theme.of(context).copyWith(
              colorScheme: Theme.of(
                context,
              ).colorScheme.copyWith(primary: AppColors.primaryPurple),
            ),
            child: child!,
          ),
    );
    if (picked != null) _setRange(picked.start, picked.end);
  }

  void _applyPreset(_Preset p) {
    final today = _day(DateTime.now());
    final lastDay = DateTime(today.year, today.month + 1, 0);
    switch (p) {
      case _Preset.fortnight:
        if (today.day <= 15) {
          _setRange(
            DateTime(today.year, today.month, 1),
            DateTime(today.year, today.month, 15),
          );
        } else {
          _setRange(DateTime(today.year, today.month, 16), lastDay);
        }
      case _Preset.monthEnd:
        _setRange(today, lastDay);
      case _Preset.next15:
        _setRange(today, today.add(const Duration(days: 14)));
      case _Preset.next30:
        _setRange(today, today.add(const Duration(days: 29)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final s = settings.strings;
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

    double net(Iterable<Transaction> txs) =>
        txs.fold(0.0, (a, t) => a + (t.isIncome ? t.amount : -t.amount));
    // En modo real solo cuenta lo ya recibido y pagado (incluidos los
    // abonos a gastos aún pendientes).
    double amt(Transaction t) => _real ? _finance.realAmount(t) : t.amount;
    final income = _txs
        .where((t) => t.isIncome)
        .fold(0.0, (a, t) => a + amt(t));
    final expenses = _txs
        .where((t) => !t.isIncome)
        .fold(0.0, (a, t) => a + amt(t));
    final toPay = _txs
        .where((t) => !t.isIncome)
        .fold(0.0, (a, t) => a + _finance.pendingAmount(t));
    final toCollect = _txs
        .where((t) => t.isIncome)
        .fold(0.0, (a, t) => a + _finance.pendingAmount(t));
    final carryAmount = _real ? _carryReal : _carryAmount;
    final opening = _carry ? carryAmount : 0.0;
    final diff = opening + income - expenses;
    // El otro balance, como referencia bajo la cifra principal.
    final otherDiff =
        _real
            ? (_carry ? _carryAmount : 0.0) + net(_txs)
            : (_carry ? _carryReal : 0.0) +
                _txs.fold(
                  0.0,
                  (a, t) =>
                      a +
                      (t.isIncome
                          ? _finance.realAmount(t)
                          : -_finance.realAmount(t)),
                );

    // Agrupar por día y calcular el acumulado.
    final days = <DateTime, List<Transaction>>{};
    for (final t in _txs) {
      days.putIfAbsent(_day(t.date), () => []).add(t);
    }
    final sortedDays = days.keys.toList()..sort();
    final running = <DateTime, double>{};
    var acc = opening;
    double? lowest;
    DateTime? lowestDay;
    for (final d in sortedDays) {
      for (final t in days[d]!) {
        final a = amt(t);
        acc += t.isIncome ? a : -a;
      }
      running[d] = acc;
      if (lowest == null || acc < lowest) {
        lowest = acc;
        lowestDay = d;
      }
    }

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
          widget.title ?? s.customPeriod,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
        children: [
          _RangeSelector(
            start: _start,
            end: _end,
            onTap: _pickRange,
            onPreset: _applyPreset,
          ),
          const SizedBox(height: 12),
          _buildSummary(
            s,
            fmt,
            income,
            expenses,
            diff,
            lowest,
            lowestDay,
            toPay,
            toCollect,
            otherDiff,
          ),
          const SizedBox(height: 8),
          _CarryToggle(
            value: _carry,
            label: s.includePrevBalance,
            subtitle: s.prevBalanceValue(fmt.format(carryAmount)),
            onChanged: (v) {
              setState(() => _carry = v);
              _persist();
            },
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (sortedDays.isEmpty)
            _buildEmpty(s)
          else
            ...sortedDays.map(
              (d) => _PeriodDayTile(
                day: d,
                transactions: days[d]!,
                running: running[d]!,
                realOnly: _real,
                onTap:
                    d.year == _finance.year
                        ? () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => DayDetail(date: d)),
                        )
                        : null,
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed:
            () => AddTransactionSheet.show(
              context,
              _finance,
              initialDate: _start,
            ),
        backgroundColor: AppColors.primaryPurple,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }

  Widget _buildSummary(
    Strings s,
    NumberFormat fmt,
    double income,
    double expenses,
    double diff,
    double? lowest,
    DateTime? lowestDay,
    double toPay,
    double toCollect,
    double otherDiff,
  ) {
    final isPositive = diff > 0;
    final isNegative = diff < 0;
    final color =
        isNegative
            ? AppColors.expenseRed
            : (isPositive ? AppColors.mintGreen : Colors.white);
    final verdict =
        _real
            ? (isNegative
                ? s.realOwe(fmt.format(-diff))
                : (isPositive ? s.realHave(fmt.format(diff)) : s.realEven))
            : (isNegative
                ? s.youWillOwe(fmt.format(-diff))
                : (isPositive
                    ? s.youWillHave(fmt.format(diff))
                    : s.evenBalance));
    final days = _end.difference(_start).inDays + 1;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.primaryPurple.withValues(alpha: 0.8),
            AppColors.primaryPurple.withValues(alpha: 0.4),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _BalanceModeToggle(
                real: _real,
                expectedLabel: s.balanceExpected,
                realLabel: s.balanceReal,
                onChanged: (v) {
                  setState(() => _real = v);
                  context.read<SettingsProvider>().setPeriodReal(v);
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.periodDays(days),
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _real ? s.realHint : s.difference,
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 6),
          Text(
            '${isPositive ? '+' : ''}${fmt.format(diff)}',
            style: TextStyle(
              color: color,
              fontSize: 32,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            verdict,
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            _real
                ? s.expectedValue(fmt.format(otherDiff))
                : s.realValue(fmt.format(otherDiff)),
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          if (lowest != null && lowest < 0 && lowestDay != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.trending_down_rounded,
                  color: AppColors.expenseRed,
                  size: 14,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    s.lowestPoint(
                      fmt.format(lowest),
                      '${lowestDay.day} ${s.monthsShort[lowestDay.month - 1].toLowerCase()}',
                    ),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              _Pill(
                icon: Icons.arrow_upward_rounded,
                label: s.income,
                value: fmt.format(income),
                color: AppColors.incomeGreen,
              ),
              const SizedBox(width: 8),
              _Pill(
                icon: Icons.arrow_downward_rounded,
                label: s.expenses,
                value: fmt.format(expenses),
                color: AppColors.expenseRed,
              ),
            ],
          ),
          if (toPay > 0 || toCollect > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.schedule_rounded,
                  color: Color(0xFFFFB347),
                  size: 14,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${s.toPay}: ${fmt.format(toPay)}   ·   '
                    '${s.toCollect}: ${fmt.format(toCollect)}',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmpty(Strings s) {
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: Column(
        children: [
          Icon(Icons.event_note_outlined, size: 52, color: AppColors.divider),
          const SizedBox(height: 12),
          Text(
            s.noMovementsInPeriod,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
          ),
        ],
      ),
    );
  }
}

enum _Preset { fortnight, monthEnd, next15, next30 }

// ─── Range selector ───────────────────────────────────────────────────────────

class _RangeSelector extends StatelessWidget {
  final DateTime start;
  final DateTime end;
  final VoidCallback onTap;
  final void Function(_Preset) onPreset;

  const _RangeSelector({
    required this.start,
    required this.end,
    required this.onTap,
    required this.onPreset,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.date_range_rounded,
                    color: AppColors.lightPurple,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${s.longDate(start)}  →  ${s.longDate(end)}',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          s.changeDates,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.edit_calendar_outlined,
                    color: AppColors.textSecondary,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _PresetChip(
                label: s.thisFortnight,
                onTap: () => onPreset(_Preset.fortnight),
              ),
              _PresetChip(
                label: s.untilMonthEnd,
                onTap: () => onPreset(_Preset.monthEnd),
              ),
              _PresetChip(
                label: s.next15Days,
                onTap: () => onPreset(_Preset.next15),
              ),
              _PresetChip(
                label: s.next30Days,
                onTap: () => onPreset(_Preset.next30),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _PresetChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: AppColors.cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.divider),
          ),
          child: Text(
            label,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ),
      ),
    );
  }
}

// ─── Carry-over toggle ────────────────────────────────────────────────────────

class _CarryToggle extends StatelessWidget {
  final bool value;
  final String label;
  final String subtitle;
  final void Function(bool) onChanged;

  const _CarryToggle({
    required this.value,
    required this.label,
    required this.subtitle,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cardBg,
      borderRadius: BorderRadius.circular(12),
      child: SwitchListTile(
        value: value,
        onChanged: onChanged,
        dense: true,
        activeThumbColor: AppColors.mintGreen,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          label,
          style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
        ),
      ),
    );
  }
}

// ─── Summary pill ─────────────────────────────────────────────────────────────

class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  const _Pill({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                  Text(
                    value,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Day tile with running balance ────────────────────────────────────────────

class _PeriodDayTile extends StatelessWidget {
  final DateTime day;
  final List<Transaction> transactions;
  final double running;
  final VoidCallback? onTap;

  /// Modo real: los pendientes se ven atenuados y no suman.
  final bool realOnly;

  const _PeriodDayTile({
    required this.day,
    required this.transactions,
    required this.running,
    required this.onTap,
    this.realOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final finance = context.watch<FinanceProvider>();
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    final net = transactions.fold(0.0, (a, t) {
      final v = realOnly ? finance.realAmount(t) : t.amount;
      return a + (t.isIncome ? v : -v);
    });
    final netColor = net >= 0 ? AppColors.incomeGreen : AppColors.expenseRed;
    final runColor =
        running >= 0 ? AppColors.textPrimary : AppColors.expenseRed;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${s.daysShort[day.weekday - 1]}, ${day.day} '
                      '${s.monthsShort[day.month - 1].toLowerCase()}',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${net >= 0 ? '+' : ''}${fmt.format(net)}',
                      style: TextStyle(
                        color: netColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ...transactions.map(
                  (t) => Padding(
                    key: ValueKey(t.id),
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Opacity(
                      opacity:
                          realOnly && !t.isPaid && !finance.isPartlyPaid(t)
                              ? 0.45
                              : 1,
                      child: Row(
                        children: [
                          Icon(
                            t.isIncome
                                ? Icons.arrow_upward_rounded
                                : Icons.arrow_downward_rounded,
                            size: 14,
                            color: txColor(t, finance),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 3,
                            child: Text(
                              t.description,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          // Se encoge (con elipsis) en pantallas angostas.
                          Flexible(flex: 2, child: PaidChip(transaction: t)),
                          const SizedBox(width: 8),
                          Text(
                            '${t.isIncome ? '+' : '-'}${fmt.format(t.amount)}',
                            style: TextStyle(
                              color: txColor(t, finance),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Divider(color: AppColors.divider, height: 14),
                Row(
                  children: [
                    Text(
                      s.runningBalance,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      fmt.format(running),
                      style: TextStyle(
                        color: runColor,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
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

/// Selector Esperado / Real del balance del periodo.
class _BalanceModeToggle extends StatelessWidget {
  final bool real;
  final String expectedLabel;
  final String realLabel;
  final ValueChanged<bool> onChanged;

  const _BalanceModeToggle({
    required this.real,
    required this.expectedLabel,
    required this.realLabel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget option(String label, bool value) {
      final selected = real == value;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? AppColors.primaryPurple : Colors.white70,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [option(expectedLabel, false), option(realLabel, true)],
      ),
    );
  }
}
