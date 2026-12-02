import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../core/app_theme.dart';
import '../core/period.dart';
import '../core/period_format.dart';
import '../models/transaction.dart';
import '../providers/finance_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/avatar/avatar_bust.dart';
import '../widgets/common/add_transaction_sheet.dart';
import '../widgets/common/modules_panel.dart';
import '../widgets/common/paid_chip.dart';
import 'avatar_screen.dart';
import 'day_detail.dart';
import 'month_detail.dart';
import 'period_detail.dart';

const _neutralBlue = Color(0xFF3D7BF4);
const _weekendAmber = Color(0xFFFFB347);

/// Días con un pago recurrente adelantado (anticipo o fin de semana).
const _earlyGold = Color(0xFFFFD54F);

/// Página que representa el periodo actual en el PageView de periodos; deja
/// deslizar hacia atrás y adelante sin límite práctico.
const _kBasePage = 100000;

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  // Vista "Mensual + Lista": tarjeta deslizable de 12 meses + cuadrícula.
  late PageController _summaryController;
  int _summaryMonth = DateTime.now().month;

  // Todas las demás vistas: PageView de periodos (lista o calendario).
  PageController? _pager;
  String? _pagerKey;
  int _offset = 0; // 0 = periodo que contiene hoy

  /// null = vista normal; true/false = lista de ingresos/gastos del periodo
  /// (al tocar la píldora correspondiente de la card de balance).
  bool? _typeFilter;

  // Evita que sincronizar la card mensual y la lista se llamen en bucle.
  bool _syncing = false;

  /// Desfase (en meses) del mes que muestra la card mensual respecto a hoy.
  int _summaryMonthOffset(FinanceProvider finance) {
    final now = DateTime.now();
    return (finance.year - now.year) * 12 + (_summaryMonth - now.month);
  }

  void _toggleFilter(bool isIncome) {
    final st = context.read<SettingsProvider>();
    final finance = context.read<FinanceProvider>();
    setState(() {
      final turningOn = _typeFilter != isIncome;
      _typeFilter = turningOn ? isIncome : null;
      // En la vista de 12 meses la lista arranca en el mes de la card.
      if (turningOn && _isMonthGrid(st)) _offset = _summaryMonthOffset(finance);
    });
  }

  /// La card mensual cambió de mes: si la lista está abierta, moverla igual.
  void _onSummaryPage(int i) {
    setState(() => _summaryMonth = i + 1);
    if (_syncing || _typeFilter == null) return;
    _offset = _summaryMonthOffset(context.read<FinanceProvider>());
    if (_pager?.hasClients ?? false) {
      _syncing = true;
      _pager!.jumpToPage(_kBasePage + _offset);
      _syncing = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _summaryController = PageController(initialPage: _summaryMonth - 1);
  }

  @override
  void dispose() {
    _summaryController.dispose();
    _pager?.dispose();
    super.dispose();
  }

  bool _isMonthGrid(SettingsProvider st) =>
      st.dashPeriod == PeriodType.monthly && !st.dashCalendar;

  String _configKey(SettingsProvider st) =>
      '${st.dashPeriod.name}|${st.biweeklyAnchor}|${st.customRange}';

  Period _periodAt(SettingsProvider st, int offset) {
    final cfg = st.periodConfig;
    return cfg.shift(cfg.containing(DateTime.now()), offset);
  }

  /// Controller del PageView de periodos. Se recrea si cambia el tipo de
  /// periodo (vuelve al actual) o si se forzó con [_resetPager].
  PageController _ensurePager(SettingsProvider st) {
    final key = _configKey(st);
    // Si el PageView se quitó de la pantalla (p. ej. al abrir la lista de
    // ingresos en la vista mensual), al volver se reengancharía en su página
    // inicial y no en la actual: se recrea en el periodo que se está viendo.
    if (_pager != null && _pagerKey == key && _pager!.hasClients) {
      return _pager!;
    }
    if (_pagerKey != null && _pagerKey != key) _offset = 0;
    final old = _pager;
    _pagerKey = key;
    _pager = PageController(initialPage: _kBasePage + _offset);
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    return _pager!;
  }

  String? _coveredKey;

  /// Pide al provider las fechas del periodo visible cuando éste cambia.
  void _ensureCovered(SettingsProvider st) {
    final key = '${_configKey(st)}|$_offset';
    if (_coveredKey == key) return;
    _coveredKey = key;
    _scheduleCover(st);
  }

  void _resetPager() {
    final old = _pager;
    _pager = null;
    _pagerKey = null;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  /// Asegura que el provider tenga cargadas las fechas del periodo visible
  /// (p. ej. al deslizar de diciembre a enero).
  void _scheduleCover(SettingsProvider st) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = _periodAt(st, _offset);
      context.read<FinanceProvider>().ensureCovers(p.start, p.end);
    });
  }

  void _onPageChanged(SettingsProvider st, int page) {
    setState(() => _offset = page - _kBasePage);
    // Lista de ingresos/gastos en la vista de 12 meses: la card la sigue.
    if (_syncing || !_isMonthGrid(st) || _typeFilter == null) return;
    final p = _periodAt(st, _offset);
    final finance = context.read<FinanceProvider>();
    if (p.start.year != finance.year) finance.loadYear(p.start.year);
    _summaryMonth = p.start.month;
    if (_summaryController.hasClients) {
      _syncing = true;
      _summaryController.jumpToPage(p.start.month - 1);
      _syncing = false;
    }
  }

  void _setCalendar(
    SettingsProvider st,
    FinanceProvider finance,
    bool calendar,
  ) {
    if (calendar == st.dashCalendar) return;
    if (st.dashPeriod == PeriodType.monthly) {
      final now = DateTime.now();
      if (calendar) {
        // El calendario abre en el mes que mostraba la tarjeta.
        _offset = (finance.year - now.year) * 12 + (_summaryMonth - now.month);
        _resetPager();
      } else {
        final p = _periodAt(st, _offset);
        _summaryMonth = p.start.month;
        final old = _summaryController;
        _summaryController = PageController(initialPage: _summaryMonth - 1);
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
        if (p.start.year != finance.year) finance.loadYear(p.start.year);
      }
    }
    st.setDashCalendar(calendar);
  }

  Future<bool> _pickAnchor(SettingsProvider st) async {
    final picked = await showDatePicker(
      context: context,
      helpText: st.strings.pickPayday,
      initialDate: st.biweeklyAnchor ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return false;
    await st.setBiweeklyAnchor(picked);
    return true;
  }

  Future<bool> _pickCustom(SettingsProvider st) async {
    final now = dayOf(DateTime.now());
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange:
          st.customRange == null
              ? DateTimeRange(start: now, end: addDays(now, 14))
              : DateTimeRange(
                start: st.customRange!.start,
                end: st.customRange!.end,
              ),
    );
    if (picked == null) return false;
    await st.setCustomRange(Period(picked.start, picked.end));
    return true;
  }

  Future<void> _onPeriodMenu(SettingsProvider st, String value) async {
    if (value == 'edit_anchor') {
      await _pickAnchor(st);
      return;
    }
    if (value == 'edit_custom') {
      await _pickCustom(st);
      return;
    }
    final type = PeriodType.values.byName(value);
    if (type == PeriodType.biweekly && st.biweeklyAnchor == null) {
      if (!await _pickAnchor(st)) return;
    }
    if (type == PeriodType.custom && st.customRange == null) {
      if (!await _pickCustom(st)) return;
    }
    await st.setDashPeriod(type);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return Consumer<FinanceProvider>(
      builder: (context, finance, _) {
        final monthGrid = _isMonthGrid(settings);
        // El personalizado es un rango fijo: no se desliza a otros periodos.
        final fixed = settings.dashPeriod == PeriodType.custom;
        if (fixed) _offset = 0;
        final filter = _typeFilter;
        // Vista de 12 meses con la lista abierta: se desliza mes a mes.
        final monthPager = monthGrid && filter != null;
        if (monthPager &&
            _periodAt(settings, _offset).start.year != finance.year) {
          // Cambiaron el año con el selector: alinear la lista a la card.
          _offset = _summaryMonthOffset(finance);
          _resetPager();
        }
        final paged = (!monthGrid && !fixed) || monthPager;
        final pager = paged ? _ensurePager(settings) : null;
        if (!monthGrid) _ensureCovered(settings);
        final period = _periodAt(settings, _offset);
        final today = DateTime.now();
        final periodTxs = finance.transactionsIn(period);

        return Scaffold(
          backgroundColor: AppColors.darkBg,
          body: CustomScrollView(
            slivers: [
              _buildAppBar(
                finance,
                settings,
                monthGrid,
                // Periodo visible (en la vista de 12 meses, el mes de la card).
                monthGrid
                    ? Period(
                      DateTime(finance.year, _summaryMonth, 1),
                      DateTime(finance.year, _summaryMonth + 1, 0),
                    )
                    : period,
              ),
              SliverToBoxAdapter(
                child:
                    monthGrid
                        ? _buildMonthlySummaryCard(finance, settings)
                        : _PeriodSummaryCard(
                          period: period,
                          type: settings.dashPeriod,
                          transactions: periodTxs,
                          selected: _typeFilter,
                          onPillTap: _toggleFilter,
                        ),
              ),
              SliverToBoxAdapter(
                child: _buildViewRow(settings, finance, monthGrid, period),
              ),
              if (filter != null && fixed)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate(
                      _typeListItems(settings, finance, period, filter),
                    ),
                  ),
                )
              else if (monthGrid && !monthPager)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                  sliver: _buildMonthGrid(finance),
                )
              else if (fixed && settings.dashCalendar)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                  sliver: SliverToBoxAdapter(
                    child: _CalendarBody(
                      period: period,
                      transactions: periodTxs,
                    ),
                  ),
                )
              else if (fixed)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                  sliver: SliverList.builder(
                    itemCount: period.days,
                    itemBuilder: (context, i) {
                      final d = addDays(period.start, i);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: SizedBox(
                          height: 58,
                          child: _DayCard(
                            date: d,
                            transactions:
                                periodTxs
                                    .where((t) => dayOf(t.date) == d)
                                    .toList(),
                            isToday: d == dayOf(today),
                          ),
                        ),
                      );
                    },
                  ),
                )
              else
                SliverFillRemaining(
                  hasScrollBody: true,
                  child: PageView.builder(
                    controller: pager,
                    onPageChanged: (i) => _onPageChanged(settings, i),
                    itemBuilder: (context, i) {
                      final p = _periodAt(settings, i - _kBasePage);
                      if (filter != null) {
                        // Lista de ingresos/gastos, deslizable por periodo.
                        return ListView(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                          children: _typeListItems(
                            settings,
                            finance,
                            p,
                            filter,
                          ),
                        );
                      }
                      final txs = finance.transactionsIn(p);
                      return settings.dashCalendar
                          ? _CalendarPage(period: p, transactions: txs)
                          : _ListPage(
                            period: p,
                            transactions: txs,
                            daily: settings.dashPeriod == PeriodType.daily,
                          );
                    },
                  ),
                ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed:
                () => AddTransactionSheet.show(
                  context,
                  finance,
                  initialDate:
                      monthGrid || period.contains(today) ? null : period.start,
                ),
            backgroundColor: AppColors.primaryPurple,
            foregroundColor: AppColors.onPrimary,
            icon: const Icon(Icons.add),
            label: Text(
              settings.strings.add,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        );
      },
    );
  }

  /// Ingresos o gastos del periodo, agrupados por fecha (más antiguo
  /// primero). Tocar un movimiento lo abre para editarlo.
  List<Widget> _typeListItems(
    SettingsProvider st,
    FinanceProvider finance,
    Period p,
    bool isIncome,
  ) {
    final s = st.strings;
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    final color = isIncome ? AppColors.incomeGreen : AppColors.expenseRed;
    final txs =
        finance.transactionsIn(p).where((t) => t.isIncome == isIncome).toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final total = txs.fold(0.0, (a, t) => a + t.amount);
    final pending = txs.fold(0.0, (a, t) => a + finance.pendingAmount(t));

    final items = <Widget>[
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            Icon(
              isIncome
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
              color: color,
              size: 16,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${isIncome ? s.income : s.expenses} · '
                    '${s.movementsCount(txs.length)}',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (pending > 0)
                    Text(
                      '${s.pendingLabel(isIncome)}: ${fmt.format(pending)}',
                      style: const TextStyle(
                        color: _weekendAmber,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
            Text(
              fmt.format(total),
              style: TextStyle(
                color: color,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close, size: 18, color: AppColors.textSecondary),
              onPressed: () => setState(() => _typeFilter = null),
            ),
          ],
        ),
      ),
    ];

    if (txs.isEmpty) {
      items.add(
        Padding(
          padding: const EdgeInsets.only(top: 32),
          child: Center(
            child: Text(
              isIncome ? s.noIncomeRegistered : s.noExpensesRegistered,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
            ),
          ),
        ),
      );
      return items;
    }

    DateTime? currentDay;
    for (final t in txs) {
      final d = dayOf(t.date);
      if (d != currentDay) {
        currentDay = d;
        final dayTotal = txs
            .where((x) => dayOf(x.date) == d)
            .fold(0.0, (a, x) => a + x.amount);
        items.add(
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: Row(
              children: [
                Text(
                  '${s.daysShort[d.weekday - 1]} ${d.day} '
                  '${s.monthsShort[d.month - 1].toLowerCase()}',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  fmt.format(dayTotal),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        );
      }
      items.add(
        _MiniTxRow(
          transaction: t,
          onTap:
              () => AddTransactionSheet.show(
                context,
                finance,
                initialTransaction: t,
              ),
        ),
      );
    }
    return items;
  }

  SliverAppBar _buildAppBar(
    FinanceProvider finance,
    SettingsProvider settings,
    bool monthGrid,
    Period visible,
  ) {
    final s = settings.strings;
    return SliverAppBar(
      backgroundColor: AppColors.darkBg,
      pinned: true,
      title: Row(
        children: [
          // Avatar: abre el panel de módulos.
          GestureDetector(
            onTap: () => showModulesPanel(context),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [AppColors.primaryPurple, AppColors.lightPurple],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                settings.aliasInitial,
                style: TextStyle(
                  color: AppColors.onPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // En teléfonos angostos los dos botones se reducen en vez de
          // desbordar la barra.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _PeriodTypeButton(
                    settings: settings,
                    onSelected: (v) => _onPeriodMenu(settings, v),
                  ),
                  const SizedBox(width: 8),
                  _SummaryButton(
                    label: s.summary,
                    onTap:
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder:
                                (_) => PeriodDetail(
                                  initial: visible,
                                  title:
                                      '${s.summary} · '
                                      '${periodRangeLabel(s, visible, settings.dashPeriod)}',
                                ),
                          ),
                        ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Fila bajo la tarjeta: ◀ periodo ▶ y el toggle Lista | Calendario.
  Widget _buildViewRow(
    SettingsProvider st,
    FinanceProvider finance,
    bool monthGrid,
    Period period,
  ) {
    final s = st.strings;
    final type = st.dashPeriod;
    final editable = type == PeriodType.custom || type == PeriodType.biweekly;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          if (monthGrid) ...[
            _YearSelector(finance: finance),
            const Spacer(),
          ] else ...[
            if (type != PeriodType.custom)
              _ArrowBtn(
                icon: Icons.chevron_left,
                onTap:
                    () => _pager?.previousPage(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeInOut,
                    ),
              ),
            Expanded(
              child: GestureDetector(
                onTap:
                    editable
                        ? () =>
                            type == PeriodType.custom
                                ? _pickCustom(st)
                                : _pickAnchor(st)
                        : null,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          periodRangeLabel(s, period, type),
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (editable) ...[
                          const SizedBox(width: 4),
                          Icon(
                            Icons.edit_calendar_outlined,
                            size: 13,
                            color: AppColors.textSecondary,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (type != PeriodType.custom)
              _ArrowBtn(
                icon: Icons.chevron_right,
                onTap:
                    () => _pager?.nextPage(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeInOut,
                    ),
              ),
          ],
          const SizedBox(width: 8),
          _ViewToggle(
            calendar: st.dashCalendar,
            listLabel: s.listView,
            calendarLabel: s.calendarView,
            onChanged: (v) => _setCalendar(st, finance, v),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthlySummaryCard(
    FinanceProvider finance,
    SettingsProvider settings,
  ) {
    final s = settings.strings;

    // Monthly mode — swipeable 12-month card
    final yearBalance = finance.yearBalance;
    final isYearPositive = yearBalance >= 0;

    return Column(
      children: [
        SizedBox(
          height: 218,
          child: PageView.builder(
            controller: _summaryController,
            itemCount: 12,
            onPageChanged: _onSummaryPage,
            itemBuilder: (context, index) {
              final month = index + 1;
              final monthData = finance.getMonthData(month);
              final monthBalance = monthData.balance;
              final isPositive = monthBalance >= 0;
              final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

              return Container(
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: AppColors.heroGradient,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.heroBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${s.balance} — ${s.monthsFull[month - 1]}',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppColors.heroMuted,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              // Una sola línea: con montos grandes se reduce en vez de
                              // saltar de renglón y desbordar la card.
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '${isPositive ? '+' : ''}${fmt.format(monthBalance)}',
                                  style: TextStyle(
                                    color:
                                        isPositive
                                            ? AppColors.mintGreen
                                            : AppColors.expenseRed,
                                    fontSize: 32,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(
                                    Icons.calendar_today_outlined,
                                    color: AppColors.heroFaint,
                                    size: 12,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      '${s.annual}: ${isYearPositive ? '+' : ''}${fmt.format(yearBalance)} ${settings.currency}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppColors.heroFaint,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        AvatarBust(
                          size: 90,
                          onTap:
                              () => openAvatar(
                                context,
                                Period(
                                  DateTime(finance.year, month, 1),
                                  DateTime(finance.year, month + 1, 0),
                                ),
                                '${s.monthsFull[month - 1]} ${finance.year}',
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _SummaryPill(
                          icon: Icons.arrow_upward_rounded,
                          label: s.income,
                          value: fmt.format(monthData.income),
                          color: AppColors.incomeGreen,
                          selected: _typeFilter == true,
                          onTap: () => _toggleFilter(true),
                        ),
                        const SizedBox(width: 8),
                        _SummaryPill(
                          icon: Icons.arrow_downward_rounded,
                          label: s.expenses,
                          value: fmt.format(monthData.expenses),
                          color: AppColors.expenseRed,
                          selected: _typeFilter == false,
                          onTap: () => _toggleFilter(false),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        _MonthDots(currentIndex: _summaryMonth - 1),
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _buildMonthGrid(FinanceProvider finance) {
    final now = DateTime.now();
    return SliverGrid(
      delegate: SliverChildBuilderDelegate((context, index) {
        final monthData = finance.monthsData[index];
        final isCurrent =
            monthData.month == now.month && finance.year == now.year;
        return _MonthCard(
          monthIndex: index,
          monthData: monthData,
          isCurrent: isCurrent,
          onTap:
              () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder:
                      (_) => MonthDetail(
                        month: monthData.month,
                        year: finance.year,
                      ),
                ),
              ),
        );
      }, childCount: 12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.1,
      ),
    );
  }
}

// ─── Period type selector (app bar) ──────────────────────────────────────────

class _PeriodTypeButton extends StatelessWidget {
  final SettingsProvider settings;
  final void Function(String) onSelected;

  const _PeriodTypeButton({required this.settings, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final s = settings.strings;
    final current = settings.dashPeriod;
    return PopupMenuButton<String>(
      onSelected: onSelected,
      color: AppColors.cardBg,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      itemBuilder:
          (_) => [
            for (final t in PeriodType.values)
              PopupMenuItem(
                value: t.name,
                child: Row(
                  children: [
                    Icon(
                      t == current
                          ? Icons.check_rounded
                          : Icons.circle_outlined,
                      size: 16,
                      color:
                          t == current
                              ? AppColors.mintGreen
                              : AppColors.textSecondary.withValues(alpha: 0.4),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      s.periodTypeLabel(t),
                      style: TextStyle(color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),
            if (current == PeriodType.biweekly ||
                current == PeriodType.custom) ...[
              const PopupMenuDivider(),
              PopupMenuItem(
                value:
                    current == PeriodType.biweekly
                        ? 'edit_anchor'
                        : 'edit_custom',
                child: Row(
                  children: [
                    Icon(
                      Icons.edit_calendar_outlined,
                      size: 16,
                      color: AppColors.lightPurple,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      current == PeriodType.biweekly
                          ? s.changePayday
                          : s.changeDates,
                      style: TextStyle(color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),
            ],
          ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.mintGreen.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.mintGreen.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.date_range_rounded,
              size: 13,
              color: AppColors.mintGreen,
            ),
            const SizedBox(width: 4),
            Text(
              s.periodTypeLabel(current),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.mintGreen,
              ),
            ),
            Icon(
              Icons.arrow_drop_down_rounded,
              size: 16,
              color: AppColors.mintGreen,
            ),
          ],
        ),
      ),
    );
  }
}

// ─── View toggle (Lista | Calendario) ────────────────────────────────────────

class _ViewToggle extends StatelessWidget {
  final bool calendar;
  final String listLabel;
  final String calendarLabel;
  final void Function(bool) onChanged;

  const _ViewToggle({
    required this.calendar,
    required this.listLabel,
    required this.calendarLabel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget seg(bool isCal, IconData icon, String label) {
      final selected = calendar == isCal;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color:
              selected
                  ? AppColors.primaryPurple.withValues(alpha: 0.35)
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected ? AppColors.textPrimary : AppColors.textSecondary,
            ),
            // Solo el segmento activo muestra su nombre, para ahorrar espacio.
            if (selected) ...[
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      );
    }

    // Todo el control es el área táctil: cada toque alterna la vista.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!calendar),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.divider),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            seg(false, Icons.view_agenda_outlined, listLabel),
            seg(true, Icons.calendar_month_outlined, calendarLabel),
          ],
        ),
      ),
    );
  }
}

// ─── Summary card for any period ─────────────────────────────────────────────

class _PeriodSummaryCard extends StatelessWidget {
  final Period period;
  final PeriodType type;
  final List<Transaction> transactions;
  final bool? selected;
  final void Function(bool isIncome) onPillTap;

  const _PeriodSummaryCard({
    required this.period,
    required this.type,
    required this.transactions,
    required this.selected,
    required this.onPillTap,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final s = settings.strings;
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    final income = transactions
        .where((t) => t.isIncome)
        .fold(0.0, (a, t) => a + t.amount);
    final expenses = transactions
        .where((t) => !t.isIncome)
        .fold(0.0, (a, t) => a + t.amount);
    final finance = context.watch<FinanceProvider>();
    final toPay = transactions
        .where((t) => !t.isIncome)
        .fold(0.0, (a, t) => a + finance.pendingAmount(t));
    final balance = income - expenses;
    final isPositive = balance >= 0;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: AppColors.heroGradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.heroBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${s.balance} — ${periodRangeLabel(s, period, type)}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.heroMuted,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    // Una sola línea: con montos grandes se reduce en vez de
                    // saltar de renglón y desbordar la card.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${isPositive ? '+' : ''}${fmt.format(balance)}',
                        style: TextStyle(
                          color:
                              isPositive
                                  ? AppColors.mintGreen
                                  : AppColors.expenseRed,
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Wrap: "Por pagar" baja de renglón si no cabe junto al
                    // tipo de periodo (el avatar ocupa la derecha).
                    Wrap(
                      spacing: 10,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${s.periodTypeLabel(type)} · ${s.periodDays(period.days)}',
                          style: TextStyle(
                            color: AppColors.heroFaint,
                            fontSize: 12,
                          ),
                        ),
                        if (toPay > 0)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.schedule_rounded,
                                color: _weekendAmber,
                                size: 12,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '${s.toPay}: ${fmt.format(toPay)}',
                                style: TextStyle(
                                  color: AppColors.heroMuted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              AvatarBust(
                size: 90,
                onTap:
                    () => openAvatar(
                      context,
                      period,
                      periodRangeLabel(s, period, type),
                    ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _SummaryPill(
                icon: Icons.arrow_upward_rounded,
                label: s.income,
                value: fmt.format(income),
                color: AppColors.incomeGreen,
                selected: selected == true,
                onTap: () => onPillTap(true),
              ),
              const SizedBox(width: 8),
              _SummaryPill(
                icon: Icons.arrow_downward_rounded,
                label: s.expenses,
                value: fmt.format(expenses),
                color: AppColors.expenseRed,
                selected: selected == false,
                onTap: () => onPillTap(false),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── List page (days of the period) ──────────────────────────────────────────

class _ListPage extends StatelessWidget {
  final Period period;
  final List<Transaction> transactions;
  final bool daily;

  const _ListPage({
    required this.period,
    required this.transactions,
    required this.daily,
  });

  List<Transaction> _of(DateTime d) =>
      transactions.where((t) => dayOf(t.date) == d).toList();

  @override
  Widget build(BuildContext context) {
    final today = dayOf(DateTime.now());
    final days = period.dayList;

    if (daily) {
      final d = days.first;
      final txs = _of(d);
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
        children: [
          SizedBox(
            height: 64,
            child: _DayCard(date: d, transactions: txs, isToday: d == today),
          ),
          const SizedBox(height: 8),
          ...txs.map((t) => _MiniTxRow(transaction: t)),
        ],
      );
    }

    if (days.length <= 7) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
        child: Column(
          children: [
            for (final d in days)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: _DayCard(
                    date: d,
                    transactions: _of(d),
                    isToday: d == today,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      itemCount: days.length,
      itemBuilder:
          (context, i) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: SizedBox(
              height: 58,
              child: _DayCard(
                date: days[i],
                transactions: _of(days[i]),
                isToday: days[i] == today,
              ),
            ),
          ),
    );
  }
}

class _MiniTxRow extends StatelessWidget {
  final Transaction transaction;
  final VoidCallback? onTap;
  const _MiniTxRow({required this.transaction, this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = transaction;
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    final color = txColor(t, context.watch<FinanceProvider>());
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap:
              onTap ??
              () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => DayDetail(date: t.date)),
              ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(
                  t.isIncome
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  size: 16,
                  color: color,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    t.description,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                    ),
                  ),
                ),
                PaidChip(transaction: t),
                const SizedBox(width: 8),
                Text(
                  '${t.isIncome ? '+' : '-'}${fmt.format(t.amount)}',
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Calendar page ───────────────────────────────────────────────────────────

/// Página del PageView: el calendario del periodo con scroll vertical.
class _CalendarPage extends StatelessWidget {
  final Period period;
  final List<Transaction> transactions;

  const _CalendarPage({required this.period, required this.transactions});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      child: _CalendarBody(period: period, transactions: transactions),
    );
  }
}

/// Calendario de los meses que toca el periodo, uno debajo de otro. Cada
/// mes muestra solo sus días reales (sin días de meses vecinos, para que
/// no haya confusión); los días fuera del periodo van apagados.
class _CalendarBody extends StatelessWidget {
  final Period period;
  final List<Transaction> transactions;

  const _CalendarBody({required this.period, required this.transactions});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final today = dayOf(DateTime.now());

    final byDay = <DateTime, List<Transaction>>{};
    for (final t in transactions) {
      byDay.putIfAbsent(dayOf(t.date), () => []).add(t);
    }

    final months = <DateTime>[];
    var m = DateTime(period.start.year, period.start.month, 1);
    final lastMonth = DateTime(period.end.year, period.end.month, 1);
    while (!m.isAfter(lastMonth)) {
      months.add(m);
      m = DateTime(m.year, m.month + 1, 1);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final cellW = constraints.maxWidth / 7;
        // Tamaño fijo: un periodo largo se recorre con scroll hacia abajo.
        final cellH = (cellW * 0.95).clamp(44.0, 62.0);

        Widget weekHeader() => SizedBox(
          height: 22,
          child: Row(
            children: [
              for (var i = 0; i < 7; i++)
                SizedBox(
                  width: cellW,
                  child: Text(
                    s.daysShort[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: i >= 5 ? _weekendAmber : AppColors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        );

        List<Widget> monthSection(DateTime month) {
          final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
          final lead = month.weekday - 1; // huecos antes del día 1
          final rows = ((lead + daysInMonth) / 7).ceil();
          return [
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 2),
              child: Text(
                '${s.monthsFull[month.month - 1]} ${month.year}',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            weekHeader(),
            for (var r = 0; r < rows; r++)
              Row(
                children: [
                  for (var c = 0; c < 7; c++)
                    SizedBox(
                      width: cellW,
                      height: cellH,
                      child: () {
                        final idx = r * 7 + c - lead;
                        if (idx < 0 || idx >= daysInMonth) {
                          return const SizedBox.shrink();
                        }
                        final d = DateTime(month.year, month.month, idx + 1);
                        return _CalendarCell(
                          date: d,
                          inPeriod: period.contains(d),
                          isToday: d == today,
                          transactions: byDay[d] ?? const [],
                        );
                      }(),
                    ),
                ],
              ),
            const SizedBox(height: 8),
          ];
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final month in months) ...monthSection(month)],
        );
      },
    );
  }
}

class _CalendarCell extends StatelessWidget {
  final DateTime date;
  final bool inPeriod;
  final bool isToday;
  final List<Transaction> transactions;

  const _CalendarCell({
    required this.date,
    required this.inPeriod,
    required this.isToday,
    required this.transactions,
  });

  @override
  Widget build(BuildContext context) {
    if (!inPeriod) {
      // Fuera del periodo: apagado y sin interacción.
      return Center(
        child: Text(
          '${date.day}',
          style: TextStyle(
            color: AppColors.textSecondary.withValues(alpha: 0.25),
            fontSize: 13,
          ),
        ),
      );
    }

    final income = transactions
        .where((t) => t.isIncome)
        .fold(0.0, (a, t) => a + t.amount);
    final expenses = transactions
        .where((t) => !t.isIncome)
        .fold(0.0, (a, t) => a + t.amount);
    final net = income - expenses;
    final hasPending = transactions.any((t) => !t.isPaid);
    final finance = context.read<FinanceProvider>();
    final hasEarly = transactions.any((t) => finance.originalDateOf(t) != null);
    final color =
        transactions.isEmpty
            ? _neutralBlue
            : (net > 0
                ? AppColors.incomeGreen
                : (net < 0 ? AppColors.expenseRed : _neutralBlue));
    final fmt = NumberFormat.compactCurrency(symbol: '\$', decimalDigits: 0);

    return Padding(
      padding: const EdgeInsets.all(2),
      // Pago adelantado: borde dorado que "brilla" con un halo difuso.
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          boxShadow:
              hasEarly
                  ? [
                    BoxShadow(
                      color: _earlyGold.withValues(alpha: 0.55),
                      blurRadius: 9,
                      spreadRadius: 0.5,
                    ),
                  ]
                  : null,
        ),
        child: Material(
          color: color.withValues(alpha: transactions.isEmpty ? 0.07 : 0.14),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap:
                () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => DayDetail(date: date)),
                ),
            // Pulsación larga: agregar directo en ese día.
            onLongPress:
                () => AddTransactionSheet.show(
                  context,
                  context.read<FinanceProvider>(),
                  initialDate: date,
                ),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color:
                      hasEarly
                          ? _earlyGold
                          : (isToday
                              ? AppColors.primaryPurple
                              : color.withValues(alpha: 0.35)),
                  width: (hasEarly || isToday) ? 1.6 : 1,
                ),
              ),
              child: Stack(
                children: [
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${date.day}',
                          style: TextStyle(
                            color:
                                isToday
                                    ? AppColors.mintGreen
                                    : AppColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (transactions.isNotEmpty)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: Text(
                                '${net >= 0 ? '+' : ''}${fmt.format(net)}',
                                style: TextStyle(
                                  color: color,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (hasPending)
                    const Positioned(
                      top: 4,
                      right: 4,
                      child: CircleAvatar(
                        radius: 2.5,
                        backgroundColor: _weekendAmber,
                      ),
                    ),
                  if (hasEarly)
                    const Positioned(
                      top: 2,
                      left: 3,
                      child: Icon(
                        Icons.fast_rewind_rounded,
                        size: 10,
                        color: _earlyGold,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Day card ─────────────────────────────────────────────────────────────────

class _DayCard extends StatelessWidget {
  final DateTime date;
  final List<Transaction> transactions;
  final bool isToday;

  const _DayCard({
    required this.date,
    required this.transactions,
    required this.isToday,
  });

  double get income =>
      transactions.where((t) => t.isIncome).fold(0.0, (s, t) => s + t.amount);

  double get expenses =>
      transactions.where((t) => !t.isIncome).fold(0.0, (s, t) => s + t.amount);

  double get balance => income - expenses;

  bool get isWeekend => date.weekday == 6 || date.weekday == 7;

  Color _bgColor(bool isToday) {
    if (isToday) return AppColors.primaryPurple.withValues(alpha: 0.15);
    if (balance > 0) return AppColors.incomeGreen.withValues(alpha: 0.08);
    if (balance < 0) return AppColors.expenseRed.withValues(alpha: 0.08);
    return _neutralBlue.withValues(alpha: 0.07);
  }

  Color _borderColor(bool isToday) {
    if (isToday) return AppColors.primaryPurple;
    if (balance > 0) return AppColors.incomeGreen.withValues(alpha: 0.45);
    if (balance < 0) return AppColors.expenseRed.withValues(alpha: 0.45);
    return _neutralBlue.withValues(alpha: 0.3);
  }

  Color _balanceColor() {
    if (balance > 0) return AppColors.incomeGreen;
    if (balance < 0) return AppColors.expenseRed;
    return _neutralBlue;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final fmt = NumberFormat.compactCurrency(symbol: '\$', decimalDigits: 0);
    final dayNameColor =
        isToday
            ? AppColors.mintGreen
            : (isWeekend ? _weekendAmber : AppColors.textSecondary);

    return GestureDetector(
      onTap:
          () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => DayDetail(date: date)),
          ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: _bgColor(isToday),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _borderColor(isToday),
            width: isToday ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            // Day name + number
            // FittedBox: en teléfonos chicos (o 7 días en poco alto) se
            // reduce en vez de desbordarse.
            SizedBox(
              width: 64,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.daysShort[date.weekday - 1],
                      style: TextStyle(
                        color: dayNameColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${date.day}',
                          style: TextStyle(
                            color:
                                isToday ? Colors.white : AppColors.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            s.monthsShort[date.month - 1],
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const Spacer(),
            // Balance
            Text(
              transactions.isEmpty
                  ? '—'
                  : '${balance >= 0 ? '+' : ''}${fmt.format(balance)}',
              style: TextStyle(
                color:
                    transactions.isEmpty ? AppColors.divider : _balanceColor(),
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: AppColors.divider, size: 16),
          ],
        ),
      ),
    );
  }
}

// ─── Month dots indicator ─────────────────────────────────────────────────────

class _MonthDots extends StatelessWidget {
  final int currentIndex;
  const _MonthDots({required this.currentIndex});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(12, (i) {
        final isActive = i == currentIndex;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          margin: const EdgeInsets.symmetric(horizontal: 2.5),
          width: isActive ? 16 : 5,
          height: 5,
          decoration: BoxDecoration(
            color: isActive ? AppColors.mintGreen : AppColors.divider,
            borderRadius: BorderRadius.circular(3),
          ),
        );
      }),
    );
  }
}

// ─── Shared widgets ───────────────────────────────────────────────────────────

/// Botón «Resumen» de la barra: abre el resumen (ingresos vs gastos,
/// acumulado diario, punto más bajo) del periodo que se está viendo.
class _SummaryButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _SummaryButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.primaryPurple.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: AppColors.primaryPurple.withValues(alpha: 0.6),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.insights_rounded,
              size: 13,
              color: AppColors.lightPurple,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: AppColors.lightPurple,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _YearSelector extends StatelessWidget {
  final FinanceProvider finance;
  const _YearSelector({required this.finance});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _ArrowBtn(
          icon: Icons.chevron_left,
          onTap: () => finance.loadYear(finance.year - 1),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            '${finance.year}',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        _ArrowBtn(
          icon: Icons.chevron_right,
          onTap: () => finance.loadYear(finance.year + 1),
        ),
      ],
    );
  }
}

class _ArrowBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  const _ArrowBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color:
              onTap != null
                  ? AppColors.cardBg
                  : AppColors.cardBg.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          icon,
          color: onTap != null ? AppColors.textSecondary : AppColors.divider,
          size: 20,
        ),
      ),
    );
  }
}

class _SummaryPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final VoidCallback? onTap;
  final bool selected;
  const _SummaryPill({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    this.onTap,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.heroPillSelected : AppColors.heroPill,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? color : Colors.transparent,
              width: 1.2,
            ),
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
                      style: TextStyle(
                        color: AppColors.heroMuted,
                        fontSize: 11,
                      ),
                    ),
                    Text(
                      value,
                      style: TextStyle(
                        color: AppColors.heroText,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(
                  selected ? Icons.expand_less : Icons.expand_more,
                  color: selected ? color : Colors.white30,
                  size: 16,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthCard extends StatelessWidget {
  final int monthIndex;
  final MonthData monthData;
  final bool isCurrent;
  final VoidCallback onTap;
  const _MonthCard({
    required this.monthIndex,
    required this.monthData,
    required this.isCurrent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final balance = monthData.balance;
    final isPositive = balance >= 0;
    final hasData = !monthData.isEmpty;
    final fmt = NumberFormat.compactCurrency(symbol: '\$', decimalDigits: 0);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(16),
          border:
              isCurrent
                  ? Border.all(color: AppColors.primaryPurple, width: 1.5)
                  : null,
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  s.monthsShort[monthIndex],
                  style: TextStyle(
                    color:
                        isCurrent
                            ? AppColors.mintGreen
                            : AppColors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (isCurrent)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryPurple.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      s.today,
                      style: TextStyle(
                        color: AppColors.mintGreen,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
            const Spacer(),
            Text(
              hasData ? '${isPositive ? '+' : ''}${fmt.format(balance)}' : '--',
              style: TextStyle(
                color:
                    hasData
                        ? (isPositive
                            ? AppColors.incomeGreen
                            : AppColors.expenseRed)
                        : AppColors.divider,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            if (hasData) _buildBar(monthData) else const SizedBox(height: 4),
            const SizedBox(height: 6),
            Row(
              children: [
                _MiniStat(
                  icon: Icons.arrow_upward_rounded,
                  value: hasData ? fmt.format(monthData.income) : '-',
                  color: AppColors.incomeGreen,
                ),
                const SizedBox(width: 8),
                _MiniStat(
                  icon: Icons.arrow_downward_rounded,
                  value: hasData ? fmt.format(monthData.spending) : '-',
                  color: AppColors.expenseRed,
                ),
                if (hasData && monthData.savings > 0) ...[
                  const SizedBox(width: 8),
                  _MiniStat(
                    icon: Icons.savings_outlined,
                    value: fmt.format(monthData.savings),
                    color: AppColors.savingsBlue,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBar(MonthData data) {
    final total = data.income + data.expenses;
    if (total == 0) return const SizedBox(height: 4);
    final incomeFraction = (data.income / total).clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Stack(
        children: [
          Container(
            height: 4,
            color: AppColors.expenseRed.withValues(alpha: 0.3),
          ),
          FractionallySizedBox(
            widthFactor: incomeFraction,
            child: Container(height: 4, color: AppColors.incomeGreen),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final IconData icon;
  final String value;
  final Color color;
  const _MiniStat({
    required this.icon,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 11),
        const SizedBox(width: 2),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
