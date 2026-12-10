import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/pantry_strings.dart';
import '../../models/pantry.dart';
import '../../providers/pantry_provider.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/common/concept_dialog.dart' show normalizeForSearch;

final pantryMoney = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
String money(num v) => pantryMoney.format(v);

String shortDate(Strings s, DateTime d) =>
    '${d.day} ${s.monthsShort[d.month - 1]}${d.year == DateTime.now().year ? '' : ' ${d.year}'}';

/// Lee un número escrito con punto o coma; null si no es válido.
double? parseNum(String text) {
  final t = text.trim().replaceAll(',', '.').replaceAll('\$', '');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

final numberInput = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];

AppBar pantryAppBar(
  BuildContext context,
  String title, {
  List<Widget>? actions,
}) => AppBar(
  backgroundColor: AppColors.darkBg,
  leading: IconButton(
    icon: Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textPrimary),
    onPressed: () => Navigator.pop(context),
  ),
  title: Text(
    title,
    style: TextStyle(
      color: AppColors.textPrimary,
      fontWeight: FontWeight.bold,
      fontSize: 18,
    ),
  ),
  actions: actions,
);

class PantryCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? borderColor;

  const PantryCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cardBg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor ?? AppColors.divider),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Barra de avance de gasto contra presupuesto (roja si se pasa).
class BudgetBar extends StatelessWidget {
  final double used;
  final double budget;
  const BudgetBar({super.key, required this.used, required this.budget});

  @override
  Widget build(BuildContext context) {
    final ratio = budget <= 0 ? (used > 0 ? 1.0 : 0.0) : used / budget;
    final over = used > budget + 0.004;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: LinearProgressIndicator(
        value: ratio.clamp(0.0, 1.0),
        minHeight: 8,
        backgroundColor: AppColors.divider,
        color:
            over
                ? AppColors.expenseRed
                : ratio > 0.85
                ? Colors.orangeAccent
                : AppColors.mintGreen,
      ),
    );
  }
}

class PriceKindTag extends StatelessWidget {
  final bool real;
  const PriceKindTag({super.key, required this.real});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final color = real ? AppColors.mintGreen : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        real ? s.pantryReal : s.pantryEstimated,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Selector Estimado / Real.
class PriceKindToggle extends StatelessWidget {
  final bool real;
  final ValueChanged<bool> onChanged;
  const PriceKindToggle({
    super.key,
    required this.real,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: false, label: Text(s.pantryEstimated)),
        ButtonSegment(value: true, label: Text(s.pantryReal)),
      ],
      selected: {real},
      onSelectionChanged: (v) => onChanged(v.first),
    );
  }
}

/// Campo con autocompletado que ofrece crear lo escrito si no existe. Al dar
/// enter: elige la coincidencia exacta o crea uno nuevo.
class CreatableField<T extends Object> extends StatefulWidget {
  final List<T> options;
  final String Function(T) label;
  final String? Function(T)? subtitle;
  final ValueChanged<T> onSelected;
  final ValueChanged<String> onCreate;
  final String hint;
  final String? helper;
  final IconData icon;
  final String initialText;
  final bool clearOnSelect;
  final bool autofocus;

  const CreatableField({
    super.key,
    required this.options,
    required this.label,
    required this.onSelected,
    required this.onCreate,
    required this.hint,
    this.subtitle,
    this.helper,
    this.icon = Icons.search_rounded,
    this.initialText = '',
    this.clearOnSelect = false,
    this.autofocus = false,
  });

  @override
  State<CreatableField<T>> createState() => _CreatableFieldState<T>();
}

/// Opción "Crear …" al final de la lista.
class _CreateOption {
  final String text;
  const _CreateOption(this.text);
}

class _CreatableFieldState<T extends Object> extends State<CreatableField<T>> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialText,
  );
  final _focus = FocusNode();

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  T? _exact(String text) {
    final n = normalizeForSearch(text);
    for (final o in widget.options) {
      if (normalizeForSearch(widget.label(o)) == n) return o;
    }
    return null;
  }

  void _pick(Object o) {
    if (o is _CreateOption) {
      widget.onCreate(o.text);
    } else {
      widget.onSelected(o as T);
    }
    if (widget.clearOnSelect) {
      _ctrl.clear();
    } else if (o is! _CreateOption) {
      _ctrl.text = widget.label(o as T);
    }
    _focus.unfocus();
  }

  void _submit(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    _pick(_exact(t) ?? _CreateOption(t));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    return RawAutocomplete<Object>(
      textEditingController: _ctrl,
      focusNode: _focus,
      displayStringForOption:
          (o) => o is _CreateOption ? o.text : widget.label(o as T),
      optionsBuilder: (value) {
        final q = normalizeForSearch(value.text);
        if (q.isEmpty) return widget.options.take(8);
        final found =
            widget.options
                .where((o) => normalizeForSearch(widget.label(o)).contains(q))
                .take(8)
                .toList();
        return [
          ...found,
          if (_exact(value.text) == null) _CreateOption(value.text.trim()),
        ];
      },
      onSelected: _pick,
      fieldViewBuilder:
          (context, ctrl, focus, _) => TextField(
            controller: ctrl,
            focusNode: focus,
            autofocus: widget.autofocus,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            style: TextStyle(color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: widget.hint,
              helperText: widget.helper,
              prefixIcon: Icon(widget.icon, color: AppColors.textSecondary),
            ),
            onSubmitted: _submit,
          ),
      optionsViewBuilder:
          (context, onSelected, options) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              color: AppColors.surfaceBg,
              elevation: 6,
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: 260,
                  maxWidth: MediaQuery.of(context).size.width - 32,
                ),
                child: ListView(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  children: [
                    for (final o in options)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          o is _CreateOption
                              ? Icons.add_circle_outline_rounded
                              : widget.icon,
                          size: 20,
                          color:
                              o is _CreateOption
                                  ? AppColors.lightPurple
                                  : AppColors.textSecondary,
                        ),
                        title: Text(
                          o is _CreateOption
                              ? s.pantryCreate(o.text)
                              : widget.label(o as T),
                          style: TextStyle(
                            color:
                                o is _CreateOption
                                    ? AppColors.lightPurple
                                    : AppColors.textPrimary,
                            fontWeight:
                                o is _CreateOption
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                          ),
                        ),
                        subtitle:
                            o is _CreateOption || widget.subtitle == null
                                ? null
                                : _sub(widget.subtitle!(o as T)),
                        onTap: () => onSelected(o),
                      ),
                  ],
                ),
              ),
            ),
          ),
    );
  }

  Widget? _sub(String? t) =>
      t == null
          ? null
          : Text(
            t,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          );
}

/// Resultado de la hoja de cantidad y precio.
class QtyPrice {
  final double qty;
  final double price;
  final bool real;

  /// Caducidad elegida (solo si se pidió con askExpiry).
  final DateTime? expiry;
  const QtyPrice(this.qty, this.price, this.real, [this.expiry]);
}

/// Hoja para capturar cantidad, precio por unidad y si el precio es real.
/// Muestra el subtotal en vivo. [onRemove] agrega un botón secundario.
Future<QtyPrice?> showQtyPriceSheet(
  BuildContext context, {
  required PantryProduct product,
  required String title,
  required String qtyLabel,
  required double qty,
  required double price,
  required bool real,
  required String confirmLabel,
  String? removeLabel,
  VoidCallback? onRemove,
  bool askExpiry = false,
  DateTime? expiry,
}) {
  return showModalBottomSheet<QtyPrice>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surfaceBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder:
        (_) => _QtyPriceSheet(
          product: product,
          title: title,
          qtyLabel: qtyLabel,
          qty: qty,
          price: price,
          real: real,
          confirmLabel: confirmLabel,
          removeLabel: removeLabel,
          onRemove: onRemove,
          askExpiry: askExpiry,
          expiry: expiry,
        ),
  );
}

class _QtyPriceSheet extends StatefulWidget {
  final PantryProduct product;
  final String title;
  final String qtyLabel;
  final double qty;
  final double price;
  final bool real;
  final String confirmLabel;
  final String? removeLabel;
  final VoidCallback? onRemove;
  final bool askExpiry;
  final DateTime? expiry;

  const _QtyPriceSheet({
    required this.product,
    required this.title,
    required this.qtyLabel,
    required this.qty,
    required this.price,
    required this.real,
    required this.confirmLabel,
    this.removeLabel,
    this.onRemove,
    this.askExpiry = false,
    this.expiry,
  });

  @override
  State<_QtyPriceSheet> createState() => _QtyPriceSheetState();
}

class _QtyPriceSheetState extends State<_QtyPriceSheet> {
  late final _qty = TextEditingController(text: formatQty(widget.qty));
  late final _price = TextEditingController(
    text: widget.price == 0 ? '' : formatQty(widget.price),
  );
  late bool _real = widget.real;
  late DateTime? _expiry = widget.expiry;

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    super.dispose();
  }

  PantryUnit get _unit => widget.product.unit;

  void _step(double delta) {
    final q = (parseNum(_qty.text) ?? 0) + delta;
    setState(() => _qty.text = formatQty(q < 0 ? 0 : _unit.round(q)));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final pantry = context.read<PantryProvider>();
    final q = parseNum(_qty.text);
    final p = parseNum(_price.text);
    final valid = q != null && q > 0 && p != null && p >= 0;
    final stock =
        widget.product.id == null ? 0.0 : pantry.stockOf(widget.product.id!);
    final step = _unit == PantryUnit.g || _unit == PantryUnit.ml ? 100.0 : 1.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 2),
            Text(
              widget.product.name,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (stock > 0) ...[
              const SizedBox(height: 6),
              Text(
                s.pantryStillHave('${formatQty(stock)} ${_unit.symbol}'),
                style: TextStyle(color: Colors.orangeAccent, fontSize: 13),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                IconButton.filledTonal(
                  onPressed: () => _step(-step),
                  icon: const Icon(Icons.remove_rounded),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _qty,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: numberInput,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 18,
                    ),
                    decoration: InputDecoration(
                      labelText: widget.qtyLabel,
                      suffixText: _unit.symbol,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  onPressed: () => _step(step),
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: numberInput,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 18),
              decoration: InputDecoration(
                labelText: '${s.pantryUnitPrice} (${_unit.symbol})',
                prefixText: '\$ ',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            PriceKindToggle(
              real: _real,
              onChanged: (v) => setState(() => _real = v),
            ),
            if (widget.askExpiry) ...[
              const SizedBox(height: 12),
              ExpiryField(
                value: _expiry,
                onChanged: (d) => setState(() => _expiry = d),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  'Subtotal',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
                const Spacer(),
                Text(
                  valid ? money(q * p) : '—',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 50,
              child: FilledButton(
                onPressed:
                    valid
                        ? () => Navigator.pop(
                          context,
                          QtyPrice(_unit.round(q), p, _real, _expiry),
                        )
                        : null,
                child: Text(widget.confirmLabel),
              ),
            ),
            if (widget.onRemove != null) ...[
              const SizedBox(height: 6),
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onRemove!();
                },
                child: Text(
                  widget.removeLabel ?? s.delete,
                  style: TextStyle(color: AppColors.expenseRed),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Encabezado de sección.
class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Fecha de caducidad opcional: toca para elegirla, X para quitarla.
class ExpiryField extends StatelessWidget {
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  const ExpiryField({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 12, right: 4),
      tileColor: AppColors.cardBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Icon(Icons.event_busy_outlined, color: Colors.orangeAccent),
      title: Text(
        s.pantryExpiry,
        style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
      ),
      subtitle: Text(
        value == null
            ? s.pantryNoExpiry
            : '${value!.day} ${s.monthsFull[value!.month - 1]} ${value!.year}',
        style: TextStyle(color: AppColors.textPrimary),
      ),
      trailing:
          value == null
              ? Icon(Icons.edit_calendar_rounded, color: AppColors.lightPurple)
              : IconButton(
                tooltip: s.pantryRemoveExpiry,
                icon: Icon(Icons.close_rounded, color: AppColors.textSecondary),
                onPressed: () => onChanged(null),
              ),
      onTap: () async {
        final now = DateTime.now();
        final d = await showDatePicker(
          context: context,
          initialDate: value ?? now,
          firstDate: DateTime(now.year - 1),
          lastDate: DateTime(now.year + 5),
        );
        if (d != null) onChanged(d);
      },
    );
  }
}

/// Elige un elemento de un catálogo (categoría, marca) o lo crea al
/// escribirlo. Con algo elegido muestra una ficha con X para quitarlo.
class CatalogPicker<T extends Object> extends StatelessWidget {
  final String label;
  final String emptyLabel;
  final String hint;
  final IconData icon;
  final List<T> options;
  final String Function(T) name;
  final T? selected;
  final ValueChanged<T?> onChanged;
  final Future<T> Function(String) create;

  const CatalogPicker({
    super.key,
    required this.label,
    required this.emptyLabel,
    required this.hint,
    required this.icon,
    required this.options,
    required this.name,
    required this.selected,
    required this.onChanged,
    required this.create,
  });

  @override
  Widget build(BuildContext context) {
    if (selected != null) {
      return InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, color: AppColors.lightPurple),
          contentPadding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                name(selected as T),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded, color: AppColors.textSecondary),
              onPressed: () => onChanged(null),
            ),
          ],
        ),
      );
    }
    return CreatableField<T>(
      options: options,
      label: name,
      hint: hint,
      helper: emptyLabel,
      icon: icon,
      clearOnSelect: true,
      onSelected: onChanged,
      onCreate: (text) async => onChanged(await create(text)),
    );
  }
}

/// "Caduca 3 dic" (naranja si faltan 3 días o menos, rojo si ya caducó).
class ExpiryTag extends StatelessWidget {
  final DateTime date;
  final DateTime? today;
  const ExpiryTag({super.key, required this.date, this.today});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final now = today ?? DateTime.now();
    final days =
        DateTime(
          date.year,
          date.month,
          date.day,
        ).difference(DateTime(now.year, now.month, now.day)).inDays;
    final color =
        days < 0
            ? AppColors.expenseRed
            : days <= 3
            ? Colors.orangeAccent
            : AppColors.textSecondary;
    final text =
        days < 0
            ? s.pantryExpiredOn(shortDate(s, date))
            : days == 0
            ? s.pantryExpiresToday
            : s.pantryExpiresOn(shortDate(s, date));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.event_busy_outlined, size: 13, color: color),
        const SizedBox(width: 3),
        // Flexible: el texto cambia con la fecha ("caduca el 10 dic.") y en
        // pantallas angostas no debe desbordar el renglón.
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
