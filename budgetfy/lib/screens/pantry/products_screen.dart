import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../core/pantry_strings.dart';
import '../../models/pantry.dart';
import '../../providers/pantry_provider.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/common/concept_dialog.dart' show normalizeForSearch;
import 'pantry_widgets.dart';
import 'categories_screen.dart';
import 'product_sheet.dart';

/// Catálogo de productos: buscar, crear, editar y eliminar.
class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _query = TextEditingController();

  /// Filtro: null = todas, -1 = sin categoría, otro = esa categoría.
  int? _filter;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _delete(PantryProduct p) async {
    final pantry = context.read<PantryProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final s = context.read<SettingsProvider>().strings;
    final ok = await pantry.deleteProduct(p);
    if (!ok) messenger.showSnackBar(SnackBar(content: Text(s.pantryInUse)));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final pantry = context.watch<PantryProvider>();
    final q = normalizeForSearch(_query.text);
    final list =
        pantry.products
            .where((p) => q.isEmpty || normalizeForSearch(p.name).contains(q))
            .where(
              (p) =>
                  _filter == null ||
                  (_filter == -1
                      ? p.categoryId == null
                      : p.categoryId == _filter),
            )
            .toList();
    final hasUncategorized = pantry.products.any((p) => p.categoryId == null);

    Widget chip(int? value, String label) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: _filter == value,
        onSelected: (_) => setState(() => _filter = value),
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.darkBg,
      appBar: pantryAppBar(
        context,
        s.pantryProducts,
        actions: [
          TextButton.icon(
            onPressed:
                () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CategoriesScreen()),
                ),
            icon: const Icon(Icons.category_outlined, size: 18),
            label: Text(s.pantryCategories),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: AppColors.primaryPurple,
        foregroundColor: AppColors.onPrimary,
        onPressed:
            () => showProductSheet(context, initialName: _query.text.trim()),
        child: const Icon(Icons.add_rounded),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
        children: [
          TextField(
            controller: _query,
            style: TextStyle(color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: s.pantrySearchProduct,
              prefixIcon: Icon(
                Icons.search_rounded,
                color: AppColors.textSecondary,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                chip(null, s.pantryAllCategories),
                for (final c in pantry.categories)
                  if (pantry.statsOf(c.id).products > 0) chip(c.id, c.name),
                if (hasUncategorized) chip(-1, s.pantryNoCategory),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (pantry.products.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Text(
                s.pantryNoProducts,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final p in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PantryCard(
                onTap: () => showProductSheet(context, product: p),
                padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            [
                              pantry.category(p.categoryId)?.name ??
                                  s.pantryNoCategory,
                              if (pantry.brand(p.brandId) != null)
                                pantry.brand(p.brandId)!.name,
                            ].join(' · '),
                            style: TextStyle(
                              color: AppColors.lightPurple,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            [
                              '${money(p.price)} / ${p.unit.symbol}',
                              '${s.pantryUsualQty}: ${formatQty(p.usualQty)} ${p.unit.symbol}',
                              if (p.isBasic) s.pantryEveryDays(p.cycleDays),
                            ].join(' · '),
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (p.isBasic)
                      Icon(
                        Icons.event_repeat_rounded,
                        size: 18,
                        color: AppColors.lightPurple,
                      ),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.textSecondary,
                      ),
                      onPressed: () => _delete(p),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
