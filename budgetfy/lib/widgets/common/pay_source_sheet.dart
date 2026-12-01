import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../models/payment_allocation.dart';
import '../../models/transaction.dart';
import '../../providers/finance_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/database_service.dart';

/// ¿Hay ingresos recibidos con dinero libre? (si no, no se ofrece elegir).
Future<bool> hasIncomeSources() async {
  try {
    return (await DatabaseService.incomeSources()).isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// Hoja opcional "¿Con qué lo pagaste?": se eligen uno o más ingresos ya
/// recibidos; cada uno aporta lo que le quede libre, en el orden en que se
/// tocan, hasta cubrir el gasto.
Future<void> showPaySourceSheet(BuildContext context, Transaction expense) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surfaceBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _PaySourceSheet(expense: expense),
  );
}

class _PaySourceSheet extends StatefulWidget {
  final Transaction expense;
  const _PaySourceSheet({required this.expense});

  @override
  State<_PaySourceSheet> createState() => _PaySourceSheetState();
}

class _PaySourceSheetState extends State<_PaySourceSheet> {
  List<IncomeSource>? _sources;

  /// Ingresos elegidos, en orden.
  final List<int> _picked = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    DatabaseService.incomeSources(forExpense: widget.expense.id).then((list) {
      if (!mounted) return;
      // Preseleccionar los ingresos con que ya estaba pagado.
      final mine = context.read<FinanceProvider>().sourcesOf(widget.expense);
      setState(() {
        _sources = list;
        _picked.addAll([
          for (final a in mine)
            if (list.any((x) => x.txId == a.incomeTxId)) a.incomeTxId,
        ]);
      });
    });
  }

  /// Cuánto toma de cada ingreso elegido (en orden, hasta cubrir el gasto).
  Map<int, double> get _split {
    var left = widget.expense.amount;
    final out = <int, double>{};
    for (final id in _picked) {
      if (left <= 0.004) break;
      final src = _sources!.firstWhere((x) => x.txId == id);
      final take = src.remaining < left ? src.remaining : left;
      out[id] = (take * 100).round() / 100;
      left -= take;
    }
    return out;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final finance = context.read<FinanceProvider>();
    final navigator = Navigator.of(context);
    try {
      await finance.payWith(widget.expense, _split);
      navigator.pop();
    } on StateError {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    final sources = _sources;
    final split = sources == null ? const <int, double>{} : _split;
    final covered = split.values.fold(0.0, (a, b) => a + b);
    final missing = widget.expense.amount - covered;
    // Estado actual del gasto (pudo marcarse pagado antes de abrir la hoja).
    final paidNow =
        context
            .watch<FinanceProvider>()
            .linked(widget.expense.id ?? -1)
            ?.isPaid ??
        widget.expense.isPaid;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.paySourceTitle,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${widget.expense.description} · ${fmt.format(widget.expense.amount)}',
                style: TextStyle(
                  color: AppColors.settledBlue,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                s.paySourceHint,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 10),
              if (sources == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (sources.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    s.noIncomeSources,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final src in sources)
                        _SourceTile(
                          source: src,
                          selected: _picked.contains(src.txId),
                          takes: split[src.txId],
                          onTap:
                              () => setState(() {
                                _picked.contains(src.txId)
                                    ? _picked.remove(src.txId)
                                    : _picked.add(src.txId);
                              }),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              if (_picked.isNotEmpty)
                Text(
                  missing <= 0.004
                      ? s.toCover(fmt.format(0))
                      : paidNow
                      ? s.restPaidUnspecified
                      : s.willRemain(fmt.format(missing)),
                  style: TextStyle(
                    color:
                        missing > 0.004
                            ? Colors.orangeAccent
                            : AppColors.mintGreen,
                    fontSize: 12.5,
                  ),
                ),
              const SizedBox(height: 8),
              SizedBox(
                height: 50,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.settledBlue,
                    foregroundColor: Colors.white,
                  ),
                  // Se permite cubrir menos del total: es un abono (o, si
                  // ya estaba pagado, el resto queda sin ingreso elegido).
                  onPressed:
                      _saving || _picked.isEmpty || covered <= 0.004
                          ? null
                          : _save,
                  child: Text(
                    missing <= 0.004
                        ? s.payWithSelected
                        : paidNow
                        ? s.save
                        : s.payPartButton(fmt.format(covered)),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(s.cancel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  final IncomeSource source;
  final bool selected;
  final double? takes;
  final VoidCallback onTap;

  const _SourceTile({
    required this.source,
    required this.selected,
    required this.takes,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    final d = source.date;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color:
            selected
                ? AppColors.partialCyan.withValues(alpha: 0.12)
                : AppColors.cardBg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
            child: Row(
              children: [
                Checkbox(
                  value: selected,
                  onChanged: (_) => onTap(),
                  activeColor: AppColors.partialCyan,
                  checkColor: Colors.black,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${d.day} ${s.monthsShort[d.month - 1]} · ${source.description}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        s.freeOf(
                          fmt.format(source.remaining),
                          fmt.format(source.amount),
                        ),
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (takes != null)
                  Text(
                    s.takeAmount(fmt.format(takes)),
                    style: TextStyle(
                      color: AppColors.partialCyan,
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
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
