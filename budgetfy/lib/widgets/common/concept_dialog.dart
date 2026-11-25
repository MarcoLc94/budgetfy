import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../models/concept.dart';
import '../../providers/concept_provider.dart';
import '../../providers/settings_provider.dart';

/// Quita acentos y pasa a minúsculas para buscar ("pension" encuentra
/// "Pensión").
String normalizeForSearch(String s) {
  const from = 'áéíóúüñÁÉÍÓÚÜÑ';
  const to = 'aeiouunAEIOUUN';
  final b = StringBuffer();
  for (final ch in s.characters) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString().toLowerCase().trim();
}

/// Ventana para crear un concepto (nombre + ingreso/gasto). Devuelve el
/// concepto creado, o null si se cancela.
Future<Concept?> showCreateConceptDialog(
  BuildContext context, {
  String initialName = '',
  required bool initialIsIncome,
}) {
  return showDialog<Concept>(
    context: context,
    builder:
        (_) => _ConceptDialog(
          initialName: initialName,
          initialIsIncome: initialIsIncome,
        ),
  );
}

/// Ventana para renombrar un concepto existente. Devuelve el nombre nuevo.
Future<String?> showRenameConceptDialog(
  BuildContext context, {
  required Concept concept,
  required int usage,
}) {
  return showDialog<String>(
    context: context,
    builder:
        (_) => _ConceptDialog(
          initialName: concept.name,
          initialIsIncome: concept.isIncome,
          renaming: concept,
          usage: usage,
        ),
  );
}

class _ConceptDialog extends StatefulWidget {
  final String initialName;
  final bool initialIsIncome;
  final Concept? renaming;
  final int usage;

  const _ConceptDialog({
    required this.initialName,
    required this.initialIsIncome,
    this.renaming,
    this.usage = 0,
  });

  @override
  State<_ConceptDialog> createState() => _ConceptDialogState();
}

class _ConceptDialogState extends State<_ConceptDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initialName,
  );
  late bool _isIncome = widget.initialIsIncome;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _renaming => widget.renaming != null;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final concepts = context.watch<ConceptProvider>();
    final name = _name.text.trim();
    final unchanged = _renaming && name == widget.renaming!.name;
    final duplicate =
        name.isNotEmpty && !unchanged && concepts.exists(name, _isIncome);
    final canSave = name.isNotEmpty && !duplicate && !unchanged && !_saving;

    Widget typeChip(bool income) {
      final selected = _isIncome == income;
      final color = income ? AppColors.incomeGreen : AppColors.expenseRed;
      return Expanded(
        child: GestureDetector(
          onTap: _renaming ? null : () => setState(() => _isIncome = income),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: selected ? color.withValues(alpha: 0.15) : null,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: selected ? color : AppColors.divider),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    income
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    size: 16,
                    color: selected ? color : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    income ? s.incomeToggle : s.expenseToggle,
                    style: TextStyle(
                      color: selected ? color : AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Future<void> save() async {
      if (!canSave) return;
      setState(() => _saving = true);
      if (_renaming) {
        Navigator.pop(context, name);
        return;
      }
      final c = await context.read<ConceptProvider>().create(name, _isIncome);
      if (context.mounted) Navigator.pop(context, c);
    }

    return AlertDialog(
      backgroundColor: AppColors.surfaceBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        _renaming ? s.editConcept : s.newConcept,
        style: TextStyle(color: AppColors.textPrimary),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(color: AppColors.textPrimary),
            decoration: InputDecoration(
              labelText: s.conceptName,
              errorText: duplicate ? s.conceptExists : null,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => save(),
          ),
          const SizedBox(height: 14),
          // El tipo no se cambia al renombrar (los movimientos ya son de un
          // tipo); al crear sí.
          Opacity(
            opacity: _renaming ? 0.5 : 1,
            child: Row(
              children: [
                typeChip(false),
                const SizedBox(width: 8),
                typeChip(true),
              ],
            ),
          ),
          if (_renaming && widget.usage > 0) ...[
            const SizedBox(height: 12),
            Text(
              s.renameUpdatesHint(widget.usage),
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            s.cancel,
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
        TextButton(
          onPressed: canSave ? save : null,
          child: Text(
            _renaming ? s.save : s.create,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}
