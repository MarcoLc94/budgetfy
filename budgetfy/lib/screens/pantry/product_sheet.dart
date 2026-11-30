import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../core/pantry_strings.dart';
import '../../models/pantry.dart';
import '../../providers/pantry_provider.dart';
import '../../providers/settings_provider.dart';
import 'pantry_widgets.dart';

/// Crea o edita un producto del catálogo. Devuelve el producto guardado.
Future<PantryProduct?> showProductSheet(
  BuildContext context, {
  PantryProduct? product,
  String initialName = '',
}) {
  return showModalBottomSheet<PantryProduct>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surfaceBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _ProductSheet(product: product, initialName: initialName),
  );
}

class _ProductSheet extends StatefulWidget {
  final PantryProduct? product;
  final String initialName;
  const _ProductSheet({this.product, required this.initialName});

  @override
  State<_ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<_ProductSheet> {
  late final PantryProduct? _p = widget.product;
  late final _name = TextEditingController(
    text: _p?.name ?? widget.initialName,
  );
  late final _price = TextEditingController(
    text: _p == null || _p.price == 0 ? '' : formatQty(_p.price),
  );
  late final _usual = TextEditingController(text: formatQty(_p?.usualQty ?? 1));
  late final _cycle = TextEditingController(text: '${_p?.cycleDays ?? 7}');
  late final _notes = TextEditingController(text: _p?.notes ?? '');
  late PantryUnit _unit = _p?.unit ?? PantryUnit.piece;
  late bool _basic = _p?.isBasic ?? false;
  late int? _categoryId = _p?.categoryId;
  late int? _brandId = _p?.brandId;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _price, _usual, _cycle, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final s = context.read<SettingsProvider>().strings;
    final name = _name.text.trim();
    final usual = parseNum(_usual.text) ?? 1;
    final cycle = int.tryParse(_cycle.text.trim()) ?? 7;
    if (name.isEmpty) return;
    setState(() => _saving = true);
    final base = _p ?? PantryProduct(name: name);
    try {
      final saved = await context.read<PantryProvider>().saveProduct(
        base.copyWith(
          name: name,
          unit: _unit,
          price: parseNum(_price.text) ?? 0,
          usualQty: usual > 0 ? _unit.round(usual) : 1,
          isBasic: _basic,
          cycleDays: cycle.clamp(1, 365),
          notes: _notes.text.trim(),
          categoryId: _categoryId,
          brandId: _brandId,
          clearCategory: _categoryId == null,
          clearBrand: _brandId == null,
        ),
      );
      if (mounted) Navigator.pop(context, saved);
    } on StateError {
      setState(() {
        _saving = false;
        _error = s.pantryDuplicate;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final text = TextStyle(color: AppColors.textPrimary);
    final pantry = context.watch<PantryProvider>();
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
                _p == null ? s.pantryNewProduct : s.pantryEditProduct,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                style: text,
                textCapitalization: TextCapitalization.sentences,
                autofocus: _p == null && widget.initialName.isEmpty,
                decoration: InputDecoration(
                  labelText: s.pantryName,
                  errorText: _error,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 12),
              CatalogPicker<PantryCategory>(
                label: s.pantryCategory,
                emptyLabel: s.pantryNoCategory,
                hint: s.pantrySearchCategory,
                icon: Icons.category_outlined,
                options: pantry.categories,
                name: (c) => c.name,
                selected: pantry.category(_categoryId),
                onChanged: (c) => setState(() => _categoryId = c?.id),
                create: pantry.categoryNamed,
              ),
              const SizedBox(height: 12),
              CatalogPicker<PantryBrand>(
                label: s.pantryBrand,
                emptyLabel: s.pantryNoBrand,
                hint: s.pantrySearchBrand,
                icon: Icons.sell_outlined,
                options: pantry.brands,
                name: (b) => b.name,
                selected: pantry.brand(_brandId),
                onChanged: (b) => setState(() => _brandId = b?.id),
                create: pantry.brandNamed,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<PantryUnit>(
                initialValue: _unit,
                dropdownColor: AppColors.surfaceBg,
                style: text,
                decoration: InputDecoration(labelText: s.pantryUnit),
                items: [
                  for (final u in PantryUnit.values)
                    DropdownMenuItem(
                      value: u,
                      child: Text('${s.unitName(u)} (${u.symbol})'),
                    ),
                ],
                onChanged: (u) => setState(() => _unit = u ?? _unit),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _price,
                      style: text,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: numberInput,
                      decoration: InputDecoration(
                        labelText: s.pantryEstPrice,
                        prefixText: '\$ ',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      controller: _usual,
                      style: text,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: numberInput,
                      decoration: InputDecoration(
                        labelText: s.pantryUsualQty,
                        suffixText: _unit.symbol,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _basic,
                onChanged: (v) => setState(() => _basic = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(s.pantryBasic, style: text),
                subtitle: Text(
                  s.pantryBasicHint,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
              if (_basic)
                Row(
                  children: [
                    Text(s.pantryEvery, style: text),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 90,
                      child: TextField(
                        controller: _cycle,
                        style: text,
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        inputFormatters: numberInput,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(s.pantryDays, style: text),
                  ],
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                style: text,
                maxLines: 2,
                decoration: InputDecoration(labelText: s.pantryNotes),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 50,
                child: FilledButton(
                  onPressed:
                      _saving || _name.text.trim().isEmpty ? null : _save,
                  child: Text(s.save),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
