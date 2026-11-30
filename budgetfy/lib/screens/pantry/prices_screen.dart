import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../core/pantry_strings.dart';
import '../../models/pantry.dart';
import '../../providers/pantry_provider.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/common/concept_dialog.dart' show normalizeForSearch;
import 'pantry_widgets.dart';

/// ¿Dónde conviene comprar? Compara por unidad los precios REALES de los
/// tickets cerrados, por lugar.
class PricesScreen extends StatefulWidget {
  const PricesScreen({super.key});

  @override
  State<PricesScreen> createState() => _PricesScreenState();
}

class _PricesScreenState extends State<PricesScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final pantry = context.watch<PantryProvider>();
    final q = normalizeForSearch(_query.text);
    final ids = pantry.prices.map((p) => p.productId).toSet();
    final products =
        ids
            .map(pantry.product)
            .whereType<PantryProduct>()
            .where((p) => q.isEmpty || normalizeForSearch(p.name).contains(q))
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );

    return Scaffold(
      backgroundColor: AppColors.darkBg,
      appBar: pantryAppBar(context, s.pantryPrices),
      body:
          ids.isEmpty
              ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    s.pantryNoPrices,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              )
              : ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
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
                  const SizedBox(height: 12),
                  for (final p in products)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ProductPrices(
                        product: p,
                        stats: pantry.pricesOf(p.id!),
                      ),
                    ),
                ],
              ),
    );
  }
}

class _ProductPrices extends StatelessWidget {
  final PantryProduct product;
  final List<PriceStat> stats;
  const _ProductPrices({required this.product, required this.stats});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final pantry = context.read<PantryProvider>();
    final unit = product.unit.symbol;
    final best = stats.first;
    final worst = stats.last;
    final saving = worst.last - best.last;

    return PantryCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  product.name,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              if (stats.length > 1 && saving > 0.004)
                Text(
                  '${s.pantryPriceDiff} ${money(saving)}/$unit',
                  style: TextStyle(
                    color: AppColors.mintGreen,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final st in stats)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    st == best && stats.length > 1
                        ? Icons.emoji_events_rounded
                        : Icons.storefront_outlined,
                    size: 18,
                    color:
                        st == best && stats.length > 1
                            ? Colors.amber
                            : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pantry.place(st.placeId)?.name ?? '—',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight:
                                st == best ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        Text(
                          '${s.pantryAvgMin(money(st.avg), money(st.min))} · '
                          '${s.pantryTimes(st.count)} · ${shortDate(s, st.lastDate)}',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${money(st.last)}/$unit',
                    style: TextStyle(
                      color:
                          st == best && stats.length > 1
                              ? AppColors.mintGreen
                              : AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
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
