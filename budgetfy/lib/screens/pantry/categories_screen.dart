import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../core/pantry_strings.dart';
import '../../models/pantry.dart';
import '../../providers/pantry_provider.dart';
import '../../providers/settings_provider.dart';
import 'pantry_widgets.dart';

/// Categorías de productos con sus números: productos, cuántos hay en casa,
/// compras vigentes y lo gastado. Crear solo pide el nombre; al editar se
/// marca si es perecedera.
class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  Future<void> _create(BuildContext context) async {
    final s = context.read<SettingsProvider>().strings;
    final pantry = context.read<PantryProvider>();
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: AppColors.surfaceBg,
            title: Text(
              s.pantryNewCategory,
              style: TextStyle(color: AppColors.textPrimary),
            ),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(color: AppColors.textPrimary),
              decoration: InputDecoration(labelText: s.pantryName),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(s.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text),
                child: Text(s.add),
              ),
            ],
          ),
    );
    ctrl.dispose();
    if (name == null || name.trim().isEmpty) return;
    await pantry.categoryNamed(name);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final pantry = context.watch<PantryProvider>();
    final none = pantry.statsOf(null);

    return Scaffold(
      backgroundColor: AppColors.darkBg,
      appBar: pantryAppBar(context, s.pantryCategories),
      floatingActionButton: FloatingActionButton(
        backgroundColor: AppColors.primaryPurple,
        foregroundColor: AppColors.onPrimary,
        onPressed: () => _create(context),
        child: const Icon(Icons.add_rounded),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
        children: [
          for (final c in pantry.categories)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _CategoryCard(
                category: c,
                stats: pantry.statsOf(c.id),
                onTap:
                    () => showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: AppColors.surfaceBg,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(24),
                        ),
                      ),
                      builder: (_) => _CategorySheet(category: c),
                    ),
              ),
            ),
          if (none.products > 0)
            _CategoryCard(category: null, stats: none, onTap: null),
        ],
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  final PantryCategory? category;
  final CategoryStats stats;
  final VoidCallback? onTap;
  const _CategoryCard({
    required this.category,
    required this.stats,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final c = category;
    final info = [
      s.pantryCatProducts(stats.products),
      if (stats.lots > 0) s.pantryCatInStock(stats.inStock, stats.lots),
      if (stats.spent > 0) s.pantryCatSpent(money(stats.spent)),
    ].join(' · ');

    return PantryCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: (c?.perishable ?? false
                      ? Colors.orangeAccent
                      : AppColors.lightPurple)
                  .withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              c == null
                  ? Icons.help_outline_rounded
                  : c.perishable
                  ? Icons.eco_outlined
                  : Icons.category_outlined,
              color:
                  c?.perishable ?? false
                      ? Colors.orangeAccent
                      : AppColors.lightPurple,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      c?.name ?? s.pantryNoCategory,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    if (c?.perishable ?? false)
                      Text(
                        c!.shelfLifeDays > 0
                            ? '${s.pantryPerishable} · ${c.shelfLifeDays} ${s.pantryDays}'
                            : s.pantryPerishable,
                        style: const TextStyle(
                          color: Colors.orangeAccent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  info,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                if (c != null)
                  Text(
                    s.pantryCreatedOn(shortDate(s, c.createdAt)),
                    style: TextStyle(
                      color: AppColors.textSecondary.withValues(alpha: 0.7),
                      fontSize: 11.5,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Editar categoría: nombre, perecedera, vida típica y eliminar.
class _CategorySheet extends StatefulWidget {
  final PantryCategory category;
  const _CategorySheet({required this.category});

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> {
  late final _name = TextEditingController(text: widget.category.name);
  late final _days = TextEditingController(
    text: '${widget.category.shelfLifeDays}',
  );
  late bool _perishable = widget.category.perishable;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _days.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = context.read<SettingsProvider>().strings;
    final name = _name.text.trim();
    if (name.isEmpty) return;
    try {
      await context.read<PantryProvider>().updateCategory(
        widget.category.copyWith(
          name: name,
          perishable: _perishable,
          shelfLifeDays: (int.tryParse(_days.text.trim()) ?? 0).clamp(0, 3650),
        ),
      );
      if (mounted) Navigator.pop(context);
    } on StateError {
      setState(() => _error = s.pantryCategoryDuplicate);
    }
  }

  Future<void> _delete() async {
    final s = context.read<SettingsProvider>().strings;
    final pantry = context.read<PantryProvider>();
    final navigator = Navigator.of(context);
    final n = pantry.statsOf(widget.category.id).products;
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: AppColors.surfaceBg,
            title: Text(
              s.pantryDeleteCategory,
              style: TextStyle(color: AppColors.textPrimary),
            ),
            content: Text(
              s.pantryDeleteCategoryBody(n),
              style: TextStyle(color: AppColors.textSecondary),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(s.cancel),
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
    if (ok != true) return;
    navigator.pop();
    await pantry.deleteCategory(widget.category);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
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
                s.pantryEditCategory,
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
                decoration: InputDecoration(
                  labelText: s.pantryName,
                  errorText: _error,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _perishable,
                onChanged: (v) => setState(() => _perishable = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(s.pantryPerishable, style: text),
                subtitle: Text(
                  s.pantryPerishableHint,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
              if (_perishable)
                TextField(
                  controller: _days,
                  style: text,
                  keyboardType: TextInputType.number,
                  inputFormatters: numberInput,
                  decoration: InputDecoration(
                    labelText: s.pantryShelfLife,
                    suffixText: s.pantryDays,
                    helperText: s.pantryShelfLifeHint,
                  ),
                ),
              const SizedBox(height: 18),
              SizedBox(
                height: 50,
                child: FilledButton(onPressed: _save, child: Text(s.save)),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: _delete,
                child: Text(
                  s.pantryDeleteCategory,
                  style: TextStyle(color: AppColors.expenseRed),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
