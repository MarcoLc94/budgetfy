import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../core/pantry_strings.dart';
import '../../models/pantry.dart';
import '../../providers/pantry_provider.dart';
import '../../providers/settings_provider.dart';
import 'pantry_widgets.dart';

/// Lo que hay en casa (lotes de los tickets cerrados). Los básicos se dan por
/// agotados al cumplirse su ciclo; aquí se confirma ("se acabó") o se corrige
/// ("aún queda"). También se marca lo que ya se usó o se echó a perder.
class InventoryScreen extends StatelessWidget {
  const InventoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final pantry = context.watch<PantryProvider>();

    // Agrupa lotes vigentes por producto.
    final byProduct = <int, List<PantryLot>>{};
    for (final l in pantry.activeLots) {
      byProduct.putIfAbsent(l.productId, () => []).add(l);
    }
    final products =
        byProduct.keys.map(pantry.product).whereType<PantryProduct>().toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    // Agrupa por categoría (las sin categoría al final).
    final groups = <int?, List<PantryProduct>>{};
    for (final p in products) {
      groups.putIfAbsent(p.categoryId, () => []).add(p);
    }
    final groupKeys =
        groups.keys.toList()..sort((a, b) {
          if (a == null) return 1;
          if (b == null) return -1;
          return (pantry.category(a)?.name ?? '').toLowerCase().compareTo(
            (pantry.category(b)?.name ?? '').toLowerCase(),
          );
        });
    final expiring = pantry.expiringLots();
    final assumed = pantry.assumedEmptyLots;
    final waste = pantry.wasteInMonth(pantry.today);

    return Scaffold(
      backgroundColor: AppColors.darkBg,
      appBar: pantryAppBar(context, s.pantryInventory),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (waste > 0)
            PantryCard(
              child: Row(
                children: [
                  Icon(
                    Icons.delete_sweep_outlined,
                    color: AppColors.expenseRed,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.pantryWasteMonth,
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                  Text(
                    money(waste),
                    style: TextStyle(
                      color: AppColors.expenseRed,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          if (expiring.isNotEmpty) ...[
            SectionTitle(s.pantryExpiringSoon),
            for (final l in expiring)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: PantryCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  borderColor: Colors.orangeAccent.withValues(alpha: 0.5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${pantry.product(l.productId)?.name ?? '—'} · '
                          '${formatQty(l.remaining)} ${pantry.product(l.productId)?.unit.symbol ?? ''}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ExpiryTag(date: l.expiresOn!, today: pantry.today),
                    ],
                  ),
                ),
              ),
          ],
          if (assumed.isNotEmpty) ...[
            SectionTitle(s.pantryAssumedEmpty),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                s.pantryAssumedEmptyHint,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                ),
              ),
            ),
            for (final l in assumed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _AssumedCard(lot: l),
              ),
          ],
          if (products.isEmpty) SectionTitle(s.pantryInHome),
          if (products.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Text(
                s.pantryEmptyHome,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final key in groupKeys) ...[
            SectionTitle(
              '${pantry.category(key)?.name ?? s.pantryNoCategory} · ${groups[key]!.length}',
            ),
            for (final p in groups[key]!)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _StockCard(product: p, lots: byProduct[p.id]!),
              ),
          ],
        ],
      ),
    );
  }
}

class _StockCard extends StatelessWidget {
  final PantryProduct product;
  final List<PantryLot> lots;
  const _StockCard({required this.product, required this.lots});

  Future<void> _editExpiry(BuildContext context, PantryLot lot) async {
    final pantry = context.read<PantryProvider>();
    final now = pantry.today;
    final d = await showDatePicker(
      context: context,
      initialDate: lot.expiresOn ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (d != null) await pantry.setLotExpiry(lot.id!, d);
  }

  Future<void> _out(BuildContext context, PantryMoveKind kind) async {
    final pantry = context.read<PantryProvider>();
    final s = context.read<SettingsProvider>().strings;
    final total = lots.fold(0.0, (a, l) => a + l.remaining);
    final ctrl = TextEditingController(text: formatQty(total));
    // null = cancelado (o tocar fuera); (null,) = todo; (n,) = esa cantidad.
    final result = await showDialog<(double?,)>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: AppColors.surfaceBg,
            title: Text(
              '${kind == PantryMoveKind.waste ? s.pantryWasteLong : s.pantryUsed} · ${product.name}',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 18),
            ),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: numberInput,
              style: TextStyle(color: AppColors.textPrimary),
              decoration: InputDecoration(
                labelText: s.pantryHowMuch,
                suffixText: product.unit.symbol,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(s.cancel),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, (null,)),
                child: Text(s.pantryAll),
              ),
              FilledButton(
                onPressed: () {
                  final v = parseNum(ctrl.text);
                  if (v == null || v <= 0) return;
                  Navigator.pop(ctx, (v,));
                },
                child: Text(s.save),
              ),
            ],
          ),
    );
    ctrl.dispose();
    if (result == null) return;
    await pantry.consume(product.id!, kind, qty: result.$1);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final total = lots.fold(0.0, (a, l) => a + l.remaining);
    final pantry = context.watch<PantryProvider>();
    final brand = pantry.brand(product.brandId)?.name;
    final showLots =
        pantry.isPerishable(product) || lots.any((l) => l.expiresOn != null);
    final newest = lots.last;
    final runsOut = lots
        .map((l) => l.exhaustOn)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);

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
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
              ),
              Text(
                '${formatQty(total)} ${product.unit.symbol}',
                style: TextStyle(
                  color: AppColors.mintGreen,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (brand != null) brand,
              if (!showLots) s.pantryBoughtOn(shortDate(s, newest.boughtAt)),
              if (runsOut != null) s.pantryRunsOut(shortDate(s, runsOut)),
            ].join(' · '),
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
          ),
          if (showLots)
            for (final l in lots)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _editExpiry(context, l),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${formatQty(l.remaining)} ${product.unit.symbol} · '
                          '${s.pantryBoughtOn(shortDate(s, l.boughtAt))}',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      if (l.expiresOn != null)
                        ExpiryTag(date: l.expiresOn!, today: pantry.today)
                      else
                        Text(
                          s.pantryNoExpiry,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.edit_calendar_rounded,
                        size: 16,
                        color: AppColors.lightPurple,
                      ),
                    ],
                  ),
                ),
              ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _out(context, PantryMoveKind.used),
                  icon: const Icon(Icons.restaurant_rounded, size: 18),
                  label: Text(s.pantryUsed),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.expenseRed,
                  ),
                  onPressed: () => _out(context, PantryMoveKind.waste),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text(s.pantryWaste),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AssumedCard extends StatelessWidget {
  final PantryLot lot;
  const _AssumedCard({required this.lot});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final pantry = context.read<PantryProvider>();
    final p = pantry.product(lot.productId);
    return PantryCard(
      borderColor: Colors.orangeAccent.withValues(alpha: 0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${p?.name ?? '—'} · ${formatQty(lot.remaining)} ${p?.unit.symbol ?? ''}',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            s.pantryBoughtOn(shortDate(s, lot.boughtAt)),
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => pantry.dismissLot(lot.id!),
                  child: Text(s.pantryGone),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonal(
                  onPressed: () => pantry.keepLot(lot.id!),
                  child: Text(s.pantryStillLeft),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
