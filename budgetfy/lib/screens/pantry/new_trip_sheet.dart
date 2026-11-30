import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../core/pantry_strings.dart';
import '../../models/pantry.dart';
import '../../providers/pantry_provider.dart';
import '../../providers/settings_provider.dart';
import 'pantry_widgets.dart';

/// Nueva despensa: fondo, lugar (se crea al escribirlo), monto a usar y
/// fecha. Devuelve la despensa creada.
Future<PantryTrip?> showNewTripSheet(BuildContext context) {
  return showModalBottomSheet<PantryTrip>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surfaceBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => const _NewTripSheet(),
  );
}

class _NewTripSheet extends StatefulWidget {
  const _NewTripSheet();

  @override
  State<_NewTripSheet> createState() => _NewTripSheetState();
}

class _NewTripSheetState extends State<_NewTripSheet> {
  PantryFund? _fund;
  PantryPlace? _place;
  final _budget = TextEditingController();
  late DateTime _date = context.read<PantryProvider>().today;
  bool _saving = false;

  /// La fecha sigue a la del fondo hasta que el usuario la cambie.
  bool _dateEdited = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Siempre el próximo fondo disponible (el más antiguo ya pagado).
    final next = context.read<PantryProvider>().nextFund;
    if (next != null) _selectFund(next);
  }

  @override
  void dispose() {
    _budget.dispose();
    super.dispose();
  }

  void _selectFund(PantryFund f) {
    _fund = f;
    _budget.text = formatQty(f.free);
    if (!_dateEdited) _date = DateTime(f.date.year, f.date.month, f.date.day);
    _error = null;
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null) {
      setState(() {
        _date = d;
        _dateEdited = true;
      });
    }
  }

  Future<void> _create() async {
    final s = context.read<SettingsProvider>().strings;
    final amount = parseNum(_budget.text);
    if (_fund == null || _place == null) return;
    if (amount == null || amount <= 0 || amount > _fund!.free + 0.004) {
      setState(() => _error = s.pantryBudgetInvalid);
      return;
    }
    setState(() => _saving = true);
    try {
      final trip = await context.read<PantryProvider>().createTrip(
        PantryTrip(
          fundTxId: _fund!.txId,
          placeId: _place!.id,
          budget: amount,
          date: _date,
        ),
      );
      if (mounted) Navigator.pop(context, trip);
    } on StateError {
      setState(() {
        _saving = false;
        _error = s.pantryBudgetInvalid;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final pantry = context.watch<PantryProvider>();
    final text = TextStyle(color: AppColors.textPrimary);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.pantryNew,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              if (_fund != null)
                InputDecorator(
                  decoration: InputDecoration(
                    labelText: s.pantryNextFund,
                    prefixIcon: Icon(
                      Icons.account_balance_wallet_outlined,
                      color: AppColors.mintGreen,
                    ),
                  ),
                  child: Text(
                    '${_fund!.description} · ${shortDate(s, _fund!.date)}\n'
                    '${s.pantryFundFree(money(_fund!.free))}',
                    style: text,
                  ),
                ),
              const SizedBox(height: 12),
              CreatableField<PantryPlace>(
                options: pantry.places,
                label: (p) => p.name,
                hint: s.pantryPlace,
                helper: _place == null ? s.pantryPlaceHint : null,
                icon: Icons.storefront_outlined,
                onSelected: (p) => setState(() => _place = p),
                onCreate: (name) async {
                  final p = await pantry.placeNamed(name);
                  if (mounted) setState(() => _place = p);
                },
              ),
              if (_place != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        size: 16,
                        color: AppColors.mintGreen,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _place!.name,
                          style: TextStyle(color: AppColors.mintGreen),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _budget,
                style: text,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: numberInput,
                decoration: InputDecoration(
                  labelText: s.pantryBudgetHere,
                  prefixText: '\$ ',
                  helperText:
                      _fund == null
                          ? null
                          : s.pantryBudgetMax(money(_fund!.free)),
                  errorText: _error,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                tileColor: AppColors.cardBg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(
                  Icons.event_rounded,
                  color: AppColors.textSecondary,
                ),
                title: Text(
                  s.date,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                subtitle: Text(
                  '${_date.day} ${s.monthsFull[_date.month - 1]} ${_date.year}',
                  style: text,
                ),
                trailing: Icon(
                  Icons.edit_calendar_rounded,
                  color: AppColors.lightPurple,
                ),
                onTap: _pickDate,
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 50,
                child: FilledButton.icon(
                  onPressed:
                      _saving || _fund == null || _place == null
                          ? null
                          : _create,
                  icon: const Icon(Icons.shopping_cart_outlined),
                  label: Text(s.pantryCreateTrip),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
