import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'payment_links_card.dart';
import '../../core/app_theme.dart';
import '../../models/recurring_series.dart';
import '../../models/transaction.dart';
import '../../providers/concept_provider.dart';
import '../../providers/finance_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/recurrence.dart';
import 'concept_dialog.dart';

class AddTransactionSheet extends StatefulWidget {
  final FinanceProvider provider;
  final DateTime? initialDate;
  final Transaction? initialTransaction;
  final bool initialIsIncome;

  const AddTransactionSheet({
    super.key,
    required this.provider,
    this.initialDate,
    this.initialTransaction,
    this.initialIsIncome = false,
  });

  static Future<void> show(
    BuildContext context,
    FinanceProvider provider, {
    DateTime? initialDate,
    Transaction? initialTransaction,
    bool initialIsIncome = false,
  }) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (_) => AddTransactionSheet(
            provider: provider,
            initialDate: initialDate,
            initialTransaction: initialTransaction,
            initialIsIncome: initialIsIncome,
          ),
    );
  }

  @override
  State<AddTransactionSheet> createState() => _AddTransactionSheetState();
}

class _AddTransactionSheetState extends State<AddTransactionSheet> {
  final _descController = TextEditingController();
  final _amountController = TextEditingController();
  final _intervalController = TextEditingController(text: '7');

  bool _isIncome = false;
  late DateTime _selectedDate;
  String _selectedCategory = 'Otro';
  final _conceptQuery = TextEditingController();

  /// Primer concepto visible del tipo (default al crear o cambiar de tipo).
  String _firstConcept(bool isIncome) {
    final list = context.read<ConceptProvider>().active(isIncome);
    return list.isEmpty ? 'Otro' : list.first.name;
  }

  bool _isRecurring = false;
  RecurringType _recurringType = RecurringType.monthly;
  bool _saving = false;
  late bool _isPaid;
  // Si el usuario tocó el interruptor, ya no se recalcula al cambiar la fecha.
  bool _paidTouched = false;
  DateTime? _until;
  int _payOffset = 0;
  bool _allowWeekendPay = false;

  bool get _isEditMode => widget.initialTransaction != null;

  /// Serie a la que pertenece el movimiento que se edita (si es recurrente).
  RecurringSeries? _series;

  /// ¿Se cambió la frecuencia o las reglas de pago de la serie?
  bool get _rulesChanged {
    final s = _series;
    if (s == null) return false;
    final interval = int.tryParse(_intervalController.text) ?? s.intervalDays;
    final adjustable = supportsPayAdjust(_recurringType);
    return _recurringType != s.type ||
        (_recurringType == RecurringType.custom &&
            interval != s.intervalDays) ||
        _until != s.endDate ||
        (adjustable ? _payOffset : 0) != s.payOffsetDays ||
        (adjustable && !_allowWeekendPay) != s.adjustWeekend;
  }

  @override
  void initState() {
    super.initState();
    final t = widget.initialTransaction;
    if (t != null) {
      _descController.text = t.description;
      _amountController.text = t.amount.toStringAsFixed(
        t.amount.truncateToDouble() == t.amount ? 0 : 2,
      );
      _isIncome = t.isIncome;
      _selectedDate = t.date;
      // Se respeta el concepto del movimiento aunque esté oculto o ya no
      // exista en el catálogo.
      _selectedCategory = t.category;
      _isRecurring = t.isRecurring;
      _recurringType = t.recurringType;
      _intervalController.text = t.recurringIntervalDays.toString();
      _isPaid = t.isPaid;
      _paidTouched = true;
      // Al editar un pago de una serie se cargan sus reglas para poder
      // cambiarlas (aplica desde este pago en adelante).
      _series = widget.provider.seriesOf(t);
      final series = _series;
      if (series != null) {
        _recurringType = series.type;
        _intervalController.text = series.intervalDays.toString();
        _until = series.endDate;
        _payOffset = series.payOffsetDays;
        _allowWeekendPay =
            supportsPayAdjust(series.type) ? !series.adjustWeekend : false;
      }
    } else {
      _selectedDate = widget.initialDate ?? DateTime.now();
      _isPaid = defaultPaidFor(_selectedDate);
      _isIncome = widget.initialIsIncome;
      _selectedCategory = _firstConcept(_isIncome);
    }
  }

  @override
  void dispose() {
    _descController.dispose();
    _amountController.dispose();
    _intervalController.dispose();
    _conceptQuery.dispose();
    super.dispose();
  }

  void _toggleType(bool isIncome) {
    setState(() {
      _isIncome = isIncome;
      _selectedCategory = _firstConcept(isIncome);
    });
  }

  Future<void> _createConcept(String name) async {
    final c = await showCreateConceptDialog(
      context,
      initialName: name,
      initialIsIncome: _isIncome,
    );
    if (c == null || !mounted) return;
    setState(() {
      // Si se creó del otro tipo, la hoja cambia a ese tipo.
      _isIncome = c.isIncome;
      _selectedCategory = c.name;
      _conceptQuery.clear();
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      // showDatePicker lanza una aserción si initialDate queda fuera del
      // rango; el selector de año del dashboard permite cualquier año.
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      builder:
          (context, child) => Theme(
            data: Theme.of(context).copyWith(
              colorScheme: ColorScheme.dark(
                primary: AppColors.primaryPurple,
                surface: AppColors.cardBg,
              ),
            ),
            child: child!,
          ),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        if (!_paidTouched) _isPaid = defaultPaidFor(picked);
        if (_until != null && _until!.isBefore(picked)) _until = picked;
      });
    }
  }

  Future<void> _pickUntil() async {
    final base = _until ?? DateTime(_selectedDate.year, 12, 31);
    final picked = await showDatePicker(
      context: context,
      initialDate: base.isBefore(_selectedDate) ? _selectedDate : base,
      firstDate: _selectedDate,
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _until = picked);
  }

  /// Pregunta si un cambio aplica solo a esta repetición o a las siguientes.
  /// Devuelve null si el usuario cancela.
  Future<_Scope?> _askScope(String title, {bool allowOnlyThis = true}) {
    final s = context.read<SettingsProvider>().strings;
    return showDialog<_Scope>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: AppColors.surfaceBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(title, style: TextStyle(color: AppColors.textPrimary)),
            content: Text(
              s.recurringEditHint,
              style: TextStyle(color: AppColors.textSecondary),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  s.cancel,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
              if (allowOnlyThis)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, _Scope.one),
                  child: Text(s.onlyThisOne),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, _Scope.following),
                child: Text(
                  s.thisAndFollowing,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
    );
  }

  bool get _isSeriesInstance =>
      widget.initialTransaction?.isRecurring == true &&
      widget.initialTransaction?.recurringGroupId != null;

  Future<void> _save() async {
    final desc = _descController.text.trim();
    final amount = double.tryParse(_amountController.text.replaceAll(',', '.'));

    if (desc.isEmpty || amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.read<SettingsProvider>().strings.fillAllFields),
        ),
      );
      return;
    }

    setState(() => _saving = true);

    try {
      final done = await _persist(desc, amount);
      if (!done) {
        if (mounted) setState(() => _saving = false);
        return;
      }
    } catch (e) {
      debugPrint('Error guardando movimiento: $e');
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
      return;
    }

    if (mounted) Navigator.of(context).pop();
  }

  /// Guarda; devuelve false si el usuario canceló la pregunta de alcance.
  Future<bool> _persist(String desc, double amount) async {
    if (_isEditMode) {
      final original = widget.initialTransaction!;
      final edited = original.copyWith(
        description: desc,
        amount: amount,
        isIncome: _isIncome,
        date: _selectedDate,
        category: _selectedCategory,
        isPaid: _isPaid,
      );
      // Cambiar frecuencia/reglas solo puede aplicar de aquí en adelante:
      // la serie termina antes de este pago y nace una nueva con las reglas
      // nuevas (y los demás cambios de descripción, monto, etc.).
      if (_isSeriesInstance && _rulesChanged) {
        final s = context.read<SettingsProvider>().strings;
        final scope = await _askScope(
          s.applyChangesTitle,
          allowOnlyThis: false,
        );
        if (scope == null) return false;
        final interval = int.tryParse(_intervalController.text) ?? 7;
        final adjustable = supportsPayAdjust(_recurringType);
        await widget.provider.replaceSeriesFrom(
          original,
          edited.copyWith(
            recurringType: _recurringType,
            recurringIntervalDays: interval > 0 ? interval : 1,
          ),
          until: _until,
          payOffsetDays: adjustable ? _payOffset : 0,
          adjustWeekend: adjustable && !_allowWeekendPay,
        );
        return true;
      }
      final seriesFieldsChanged =
          desc != original.description ||
          amount != original.amount ||
          _isIncome != original.isIncome ||
          _selectedCategory != original.category;
      if (_isSeriesInstance && seriesFieldsChanged) {
        final scope = await _askScope(
          context.read<SettingsProvider>().strings.applyChangesTitle,
        );
        if (scope == null) return false;
        if (scope == _Scope.following) {
          await widget.provider.updateSeriesFrom(edited);
          return true;
        }
      }
      // Movimiento único que se vuelve recurrente: nace una serie desde su
      // fecha y este movimiento pasa a ser su primer pago.
      if (!_isSeriesInstance && _isRecurring) {
        final interval = int.tryParse(_intervalController.text) ?? 7;
        final adjustable = supportsPayAdjust(_recurringType);
        await widget.provider.convertToRecurring(
          original,
          edited.copyWith(
            isRecurring: true,
            recurringType: _recurringType,
            recurringIntervalDays: interval > 0 ? interval : 1,
          ),
          until: _until,
          payOffsetDays: adjustable ? _payOffset : 0,
          adjustWeekend: adjustable && !_allowWeekendPay,
        );
        return true;
      }
      await widget.provider.update(edited);
    } else {
      final interval = int.tryParse(_intervalController.text) ?? 7;
      await widget.provider.add(
        Transaction(
          description: desc,
          amount: amount,
          isIncome: _isIncome,
          date: _selectedDate,
          category: _selectedCategory,
          isRecurring: _isRecurring,
          recurringType: _recurringType,
          recurringIntervalDays: interval > 0 ? interval : 1,
          isPaid: _isPaid,
        ),
        until: _isRecurring ? _until : null,
        payOffsetDays: supportsPayAdjust(_recurringType) ? _payOffset : 0,
        adjustWeekend: supportsPayAdjust(_recurringType) && !_allowWeekendPay,
      );
    }
    return true;
  }

  Future<void> _confirmDelete() async {
    final s = context.read<SettingsProvider>().strings;
    if (_isSeriesInstance) {
      final scope = await _askScope(s.deleteRecurringTitle);
      if (scope == null || !mounted) return;
      final t = widget.initialTransaction!;
      if (scope == _Scope.following) {
        await widget.provider.deleteSeriesFrom(t);
      } else if (t.id != null) {
        await widget.provider.delete(t.id!);
      }
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: AppColors.surfaceBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              s.deleteTransaction,
              style: TextStyle(color: AppColors.textPrimary),
            ),
            content: Text(
              s.deleteTransactionConfirm,
              style: TextStyle(color: AppColors.textSecondary),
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
                  s.delete,
                  style: TextStyle(color: AppColors.expenseRed),
                ),
              ),
            ],
          ),
    );

    if (confirmed == true && mounted) {
      final id = widget.initialTransaction!.id;
      if (id != null) await widget.provider.delete(id);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final concepts = context.watch<ConceptProvider>();
    final query = normalizeForSearch(_conceptQuery.text);
    final names = [for (final c in concepts.active(_isIncome)) c.name];
    // El concepto del movimiento editado se muestra aunque esté oculto.
    if (!names.contains(_selectedCategory)) names.insert(0, _selectedCategory);
    final categories =
        query.isEmpty
            ? names
            : names
                .where(
                  (n) =>
                      normalizeForSearch(n).contains(query) ||
                      normalizeForSearch(s.categoryLabel(n)).contains(query),
                )
                .toList();
    final typed = _conceptQuery.text.trim();
    final canCreate = typed.isNotEmpty && !concepts.exists(typed, _isIncome);
    final bottomPadding = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(24, 20, 24, 24 + bottomPadding),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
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
            const SizedBox(height: 20),
            Text(
              _isEditMode ? s.editTransaction : s.newTransaction,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 20),
            if (_isEditMode)
              PaymentLinksCard(transaction: widget.initialTransaction!),
            _TypeToggle(isIncome: _isIncome, onToggle: _toggleType),
            const SizedBox(height: 20),
            TextField(
              controller: _descController,
              style: TextStyle(color: AppColors.textPrimary),
              decoration: InputDecoration(labelText: s.description),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
              ],
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
              decoration: InputDecoration(
                labelText: s.amount,
                prefixText: '\$ ',
                prefixStyle: TextStyle(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 12),
            _DateField(date: _selectedDate, onTap: _pickDate),
            // En una serie nueva cada repetición nace pagada o pendiente
            // según su propia fecha, así que el interruptor no aplica.
            if (_isEditMode || !_isRecurring) ...[
              const SizedBox(height: 12),
              _PaidToggle(
                value: _isPaid,
                label: s.alreadyPaidQuestion(_isIncome),
                isIncome: _isIncome,
                onChanged:
                    (v) => setState(() {
                      _isPaid = v;
                      _paidTouched = true;
                    }),
              ),
            ],
            if (_isSeriesInstance) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.repeat_rounded,
                    size: 14,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      s.recurringEditHint,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              if (_series != null)
                _RecurringOptions(
                  selectedType: _recurringType,
                  onTypeChanged: (t) => setState(() => _recurringType = t),
                  intervalController: _intervalController,
                  until: _until,
                  onUntilTap: _pickUntil,
                  onNoEnd: () => setState(() => _until = null),
                  payOffset: _payOffset,
                  onPayOffset: (v) => setState(() => _payOffset = v),
                  allowWeekendPay: _allowWeekendPay,
                  onAllowWeekendPay:
                      (v) => setState(() => _allowWeekendPay = v),
                ),
            ],
            // Al crear, o al editar un movimiento único (para volverlo
            // recurrente). Los pagos de una serie usan las opciones de arriba.
            if (!_isSeriesInstance) ...[
              const SizedBox(height: 12),
              _RecurringToggle(
                value: _isRecurring,
                onChanged: (v) => setState(() => _isRecurring = v),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                child:
                    _isRecurring
                        ? _RecurringOptions(
                          selectedType: _recurringType,
                          onTypeChanged:
                              (t) => setState(() => _recurringType = t),
                          intervalController: _intervalController,
                          until: _until,
                          onUntilTap: _pickUntil,
                          onNoEnd: () => setState(() => _until = null),
                          payOffset: _payOffset,
                          onPayOffset: (v) => setState(() => _payOffset = v),
                          allowWeekendPay: _allowWeekendPay,
                          onAllowWeekendPay:
                              (v) => setState(() => _allowWeekendPay = v),
                        )
                        : const SizedBox.shrink(),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              s.category,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 8),
            // Buscar entre los conceptos; si no existe, ofrecer crearlo.
            SizedBox(
              height: 42,
              child: TextField(
                controller: _conceptQuery,
                onChanged: (_) => setState(() {}),
                style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
                decoration: InputDecoration(
                  hintText: s.searchOrCreateConcept,
                  hintStyle: TextStyle(
                    color: AppColors.textSecondary.withValues(alpha: 0.7),
                    fontSize: 13,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  suffixIcon:
                      _conceptQuery.text.isEmpty
                          ? null
                          : IconButton(
                            icon: Icon(
                              Icons.close,
                              size: 16,
                              color: AppColors.textSecondary,
                            ),
                            onPressed:
                                () => setState(() => _conceptQuery.clear()),
                          ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cat in categories)
                  _CategoryChip(
                    label: s.categoryLabel(cat),
                    selected: cat == _selectedCategory,
                    isIncome: _isIncome,
                    isSavings: !_isIncome && cat == kSavingsCategory,
                    onTap: () => setState(() => _selectedCategory = cat),
                  ),
                if (canCreate)
                  GestureDetector(
                    onTap: () => _createConcept(typed),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primaryPurple.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: AppColors.primaryPurple.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.add_rounded,
                            size: 16,
                            color: AppColors.lightPurple,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              s.createConceptNamed(typed),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.lightPurple,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (categories.isEmpty && !canCreate)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  s.noConceptMatch,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      _isIncome
                          ? AppColors.incomeGreen
                          : AppColors.primaryPurple,
                  foregroundColor:
                      _isIncome ? AppColors.darkBg : AppColors.textPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child:
                    _saving
                        ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : Text(
                          _isEditMode ? s.update : s.save,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
              ),
            ),
            if (_isEditMode) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  onPressed: _saving ? null : _confirmDelete,
                  icon: Icon(
                    Icons.delete_outline,
                    color: AppColors.expenseRed,
                    size: 18,
                  ),
                  label: Text(
                    s.deleteTransaction,
                    style: TextStyle(color: AppColors.expenseRed),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─── Type toggle ──────────────────────────────────────────────────────────────

class _TypeToggle extends StatelessWidget {
  final bool isIncome;
  final void Function(bool) onToggle;

  const _TypeToggle({required this.isIncome, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          _ToggleOption(
            label: s.expenseToggle,
            icon: Icons.arrow_downward_rounded,
            selected: !isIncome,
            color: AppColors.expenseRed,
            onTap: () => onToggle(false),
          ),
          _ToggleOption(
            label: s.incomeToggle,
            icon: Icons.arrow_upward_rounded,
            selected: isIncome,
            color: AppColors.incomeGreen,
            onTap: () => onToggle(true),
          ),
        ],
      ),
    );
  }
}

class _ToggleOption extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  const _ToggleOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color:
                selected ? color.withValues(alpha: 0.15) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border:
                selected
                    ? Border.all(color: color.withValues(alpha: 0.4))
                    : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: selected ? color : AppColors.textSecondary,
                size: 18,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: selected ? color : AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Date field ───────────────────────────────────────────────────────────────

class _DateField extends StatelessWidget {
  final DateTime date;
  final VoidCallback onTap;

  const _DateField({required this.date, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final label = context.watch<SettingsProvider>().strings.longDate(date);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              Icons.calendar_today_outlined,
              color: AppColors.textSecondary,
              size: 18,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 15),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Recurring toggle ─────────────────────────────────────────────────────────

class _RecurringToggle extends StatelessWidget {
  final bool value;
  final void Function(bool) onChanged;

  const _RecurringToggle({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color:
              value
                  ? AppColors.primaryPurple.withValues(alpha: 0.12)
                  : AppColors.cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color:
                value
                    ? AppColors.primaryPurple.withValues(alpha: 0.6)
                    : AppColors.divider,
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.repeat_rounded,
              color: value ? AppColors.lightPurple : AppColors.textSecondary,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                context.watch<SettingsProvider>().strings.recurrente,
                style: TextStyle(
                  color:
                      value ? AppColors.textPrimary : AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
            Checkbox(
              value: value,
              onChanged: (v) => onChanged(v ?? false),
              activeColor: AppColors.primaryPurple,
              checkColor: Colors.white,
              side: BorderSide(
                color: value ? AppColors.primaryPurple : AppColors.divider,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Recurring options (expanded when toggle is on) ───────────────────────────

String _recurringLabel(BuildContext context, RecurringType type) {
  final s = context.read<SettingsProvider>().strings;
  switch (type) {
    case RecurringType.daily:
      return s.isEn ? 'Daily' : 'Diario';
    case RecurringType.weekly:
      return s.weekly;
    case RecurringType.biweekly:
      return s.isEn ? 'Every 14 days' : 'Catorcenal';
    case RecurringType.fortnight:
      return s.isEn ? '15th & end' : 'Quincenal';
    case RecurringType.monthly:
      return s.monthly;
    case RecurringType.custom:
      return s.custom;
  }
}

class _RecurringOptions extends StatelessWidget {
  final RecurringType selectedType;
  final void Function(RecurringType) onTypeChanged;
  final TextEditingController intervalController;
  final DateTime? until;
  final VoidCallback onUntilTap;
  final VoidCallback onNoEnd;
  final int payOffset;
  final void Function(int) onPayOffset;
  final bool allowWeekendPay;
  final void Function(bool) onAllowWeekendPay;

  const _RecurringOptions({
    required this.selectedType,
    required this.onTypeChanged,
    required this.intervalController,
    required this.until,
    required this.onUntilTap,
    required this.onNoEnd,
    required this.payOffset,
    required this.onPayOffset,
    required this.allowWeekendPay,
    required this.onAllowWeekendPay,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        // 6 frecuencias: se acomodan en 2 renglones si no caben.
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children:
              RecurringType.values.map((type) {
                final selected = selectedType == type;
                return GestureDetector(
                  onTap: () => onTypeChanged(type),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 12,
                    ),
                    decoration: BoxDecoration(
                      color:
                          selected
                              ? AppColors.primaryPurple.withValues(alpha: 0.2)
                              : AppColors.cardBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color:
                            selected
                                ? AppColors.primaryPurple.withValues(alpha: 0.7)
                                : AppColors.divider,
                      ),
                    ),
                    child: Text(
                      _recurringLabel(context, type),
                      style: TextStyle(
                        color:
                            selected
                                ? AppColors.lightPurple
                                : AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.normal,
                      ),
                    ),
                  ),
                );
              }).toList(),
        ),
        if (selectedType == RecurringType.custom) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                context.watch<SettingsProvider>().strings.every,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 64,
                height: 40,
                child: TextField(
                  controller: intervalController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    filled: true,
                    fillColor: AppColors.cardBg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                context.watch<SettingsProvider>().strings.days,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
              ),
            ],
          ),
        ],
        if (supportsPayAdjust(selectedType)) ...[
          const SizedBox(height: 10),
          _PayAdjustOptions(
            payOffset: payOffset,
            onPayOffset: onPayOffset,
            allowWeekendPay: allowWeekendPay,
            onAllowWeekendPay: onAllowWeekendPay,
          ),
        ],
        const SizedBox(height: 10),
        _UntilRow(until: until, onUntilTap: onUntilTap, onNoEnd: onNoEnd),
        const SizedBox(height: 4),
      ],
    );
  }
}

/// Ajustes del día real de pago para sueldos: anticipo y fines de semana.
class _PayAdjustOptions extends StatelessWidget {
  final int payOffset;
  final void Function(int) onPayOffset;
  final bool allowWeekendPay;
  final void Function(bool) onAllowWeekendPay;

  const _PayAdjustOptions({
    required this.payOffset,
    required this.onPayOffset,
    required this.allowWeekendPay,
    required this.onAllowWeekendPay,
  });

  static const _maxOffset = 5;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    Widget stepBtn(IconData icon, VoidCallback? onTap) => GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.divider),
        ),
        child: Icon(
          icon,
          size: 16,
          color: onTap == null ? AppColors.divider : AppColors.textPrimary,
        ),
      ),
    );

    // Material (no Container con color) para que el CheckboxListTile pinte
    // bien su efecto al tocarlo.
    return Material(
      color: AppColors.cardBg.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.payEarly,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ),
                stepBtn(
                  Icons.remove,
                  payOffset > 0 ? () => onPayOffset(payOffset - 1) : null,
                ),
                SizedBox(
                  width: 96,
                  child: Text(
                    s.daysBeforeLabel(payOffset),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                stepBtn(
                  Icons.add,
                  payOffset < _maxOffset
                      ? () => onPayOffset(payOffset + 1)
                      : null,
                ),
                const SizedBox(width: 8),
              ],
            ),
            CheckboxListTile(
              value: allowWeekendPay,
              onChanged: (v) => onAllowWeekendPay(v ?? false),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: AppColors.primaryPurple,
              title: Text(
                s.allowWeekendPay,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
              ),
              subtitle: Text(
                s.weekendPayHint,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UntilRow extends StatelessWidget {
  final DateTime? until;
  final VoidCallback onUntilTap;
  final VoidCallback onNoEnd;

  const _UntilRow({
    required this.until,
    required this.onUntilTap,
    required this.onNoEnd,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    Widget chip(String label, bool selected, VoidCallback onTap) => Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          decoration: BoxDecoration(
            color:
                selected
                    ? AppColors.primaryPurple.withValues(alpha: 0.2)
                    : AppColors.cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color:
                  selected
                      ? AppColors.primaryPurple.withValues(alpha: 0.7)
                      : AppColors.divider,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? AppColors.lightPurple : AppColors.textSecondary,
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.normal,
            ),
          ),
        ),
      ),
    );

    return Row(
      children: [
        Text(
          s.untilLabel,
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(width: 10),
        chip(s.noEnd, until == null, onNoEnd),
        const SizedBox(width: 6),
        chip(
          until == null ? s.untilDate : s.longDate(until!),
          until != null,
          onUntilTap,
        ),
      ],
    );
  }
}

// ─── Paid toggle ──────────────────────────────────────────────────────────────

class _PaidToggle extends StatelessWidget {
  final bool value;
  final String label;
  final bool isIncome;
  final void Function(bool) onChanged;

  const _PaidToggle({
    required this.value,
    required this.label,
    required this.isIncome,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final color = isIncome ? AppColors.incomeGreen : AppColors.mintGreen;
    return Material(
      color: AppColors.cardBg,
      borderRadius: BorderRadius.circular(12),
      child: SwitchListTile(
        value: value,
        onChanged: onChanged,
        dense: true,
        activeThumbColor: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        secondary: Icon(
          value ? Icons.check_circle_rounded : Icons.schedule_rounded,
          color: value ? color : AppColors.textSecondary,
          size: 20,
        ),
        title: Text(
          label,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

enum _Scope { one, following }

// ─── Category chip ────────────────────────────────────────────────────────────

class _CategoryChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool isIncome;
  final bool isSavings;
  final VoidCallback onTap;

  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.isIncome,
    this.isSavings = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        isSavings
            ? AppColors.savingsBlue
            : (isIncome ? AppColors.incomeGreen : AppColors.primaryPurple);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.2) : AppColors.cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? color : AppColors.divider),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? color : AppColors.textSecondary,
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}
