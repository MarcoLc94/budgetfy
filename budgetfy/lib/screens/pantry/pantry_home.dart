import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/pantry_strings.dart';
import '../../models/pantry.dart';
import '../../providers/finance_provider.dart';
import '../../providers/pantry_provider.dart';
import '../../providers/settings_provider.dart';
import 'inventory_screen.dart';
import 'new_trip_sheet.dart';
import 'pantry_widgets.dart';
import 'prices_screen.dart';
import 'products_screen.dart';
import 'trip_screen.dart';

/// Módulo Despensa: dinero disponible (fondos pagados de la categoría
/// Despensa), despensas abiertas, tickets y accesos a Mi despensa, precios y
/// productos.
class PantryHome extends StatefulWidget {
  const PantryHome({super.key});

  @override
  State<PantryHome> createState() => _PantryHomeState();
}

class _PantryHomeState extends State<PantryHome> {
  late final FinanceProvider _finance = context.read<FinanceProvider>();

  @override
  void initState() {
    super.initState();
    context.read<PantryProvider>().load();
    // Marcar un fondo como pagado (o editarlo) en Presupuesto lo actualiza.
    _finance.addListener(_onFinance);
  }

  @override
  void dispose() {
    _finance.removeListener(_onFinance);
    super.dispose();
  }

  void _onFinance() {
    if (!_finance.isLoading) context.read<PantryProvider>().refreshFunds();
  }

  Future<void> _newTrip() async {
    final navigator = Navigator.of(context);
    final trip = await showNewTripSheet(context);
    if (trip == null) return;
    navigator.push(
      MaterialPageRoute(
        builder: (_) => TripScreen(tripId: trip.id!, offerSuggestions: true),
      ),
    );
  }

  void _open(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final pantry = context.watch<PantryProvider>();
    final canCreate = pantry.availableFunds.isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.darkBg,
      appBar: pantryAppBar(context, s.pantry),
      body:
          !pantry.loaded
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                onRefresh: pantry.load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    _Summary(pantry: pantry),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 52,
                      child: FilledButton.icon(
                        onPressed: canCreate ? _newTrip : null,
                        icon: const Icon(Icons.add_shopping_cart_rounded),
                        label: Text(s.pantryNew),
                      ),
                    ),
                    if (!canCreate)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                        child: Text(
                          s.pantryNoFundsHint(s.categoryLabel(kPantryCategory)),
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _Shortcut(
                          icon: Icons.kitchen_outlined,
                          label: s.pantryInventory,
                          onTap: () => _open(const InventoryScreen()),
                        ),
                        const SizedBox(width: 8),
                        _Shortcut(
                          icon: Icons.price_check_rounded,
                          label: s.pantryPrices,
                          onTap: () => _open(const PricesScreen()),
                        ),
                        const SizedBox(width: 8),
                        _Shortcut(
                          icon: Icons.inventory_2_outlined,
                          label: s.pantryProducts,
                          onTap: () => _open(const ProductsScreen()),
                        ),
                      ],
                    ),
                    if (pantry.expiringLots().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      PantryCard(
                        onTap: () => _open(const InventoryScreen()),
                        borderColor: Colors.orangeAccent.withValues(alpha: 0.6),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.event_busy_outlined,
                              color: Colors.orangeAccent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                s.pantryExpiringCount(
                                  pantry.expiringLots().length,
                                ),
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: AppColors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ],
                    SectionTitle('${s.pantryFunds} · ${pantry.funds.length}'),
                    _FundsList(pantry: pantry),
                    if (pantry.openTrips.isNotEmpty) ...[
                      SectionTitle(s.pantryOpen),
                      for (final t in pantry.openTrips)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _TripCard(
                            trip: t,
                            onTap: () => _open(TripScreen(tripId: t.id!)),
                          ),
                        ),
                    ],
                    SectionTitle(s.pantryTickets),
                    if (pantry.closedTrips.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          s.pantryNoTrips,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                    for (final t in pantry.closedTrips)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _TripCard(
                          trip: t,
                          onTap: () => _open(TripScreen(tripId: t.id!)),
                        ),
                      ),
                  ],
                ),
              ),
    );
  }
}

class _Summary extends StatelessWidget {
  final PantryProvider pantry;
  const _Summary({required this.pantry});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final today = pantry.today;
    final waste = pantry.wasteInMonth(today);

    Widget stat(String label, String value, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 2,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11.5),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          colors: [
            AppColors.primaryPurple.withValues(alpha: 0.55),
            AppColors.cardBg,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.pantryFree,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              money(pantry.freeMoney),
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 32,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              stat(
                s.pantryReserved,
                money(pantry.reservedMoney),
                Colors.orangeAccent,
              ),
              const SizedBox(width: 10),
              stat(
                s.pantrySpentMonth,
                money(pantry.spentInMonth(today)),
                AppColors.textPrimary,
              ),
              const SizedBox(width: 10),
              stat(
                s.pantryWasteMonth,
                money(waste),
                waste > 0 ? AppColors.expenseRed : AppColors.textSecondary,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Shortcut({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: PantryCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        child: Column(
          children: [
            Icon(icon, color: AppColors.lightPurple),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Todos los fondos (gastos de Despensa de Presupuesto) en una lista de
/// altura limitada con su propio scroll.
class _FundsList extends StatelessWidget {
  final PantryProvider pantry;
  const _FundsList({required this.pantry});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final funds = pantry.fundsByDate;
    final next = pantry.nextFund;
    if (funds.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          s.pantryNoFunds,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.3,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.divider),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Scrollbar(
            child: ListView.separated(
              shrinkWrap: true,
              primary: false,
              padding: EdgeInsets.zero,
              itemCount: funds.length,
              separatorBuilder:
                  (_, _) => Divider(height: 1, color: AppColors.divider),
              itemBuilder:
                  (_, i) => _FundRow(
                    fund: funds[i],
                    isNext: funds[i].txId == next?.txId,
                    trips: pantry.tripsOf(funds[i].txId).length,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FundRow extends StatelessWidget {
  final PantryFund fund;
  final bool isNext;
  final int trips;
  const _FundRow({
    required this.fund,
    required this.isNext,
    required this.trips,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final usedUp = fund.isPaid && fund.free <= 0.004;
    final (status, color) =
        !fund.isPaid
            ? (s.pantryFundPending, const Color(0xFFFFB347))
            : usedUp
            ? (s.pantryFundUsedUp, AppColors.textSecondary)
            : (s.pantryFundFree(money(fund.free)), AppColors.mintGreen);

    return Container(
      color: isNext ? AppColors.mintGreen.withValues(alpha: 0.08) : null,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Opacity(
        opacity: usedUp ? 0.6 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  fund.isPaid
                      ? Icons.account_balance_wallet_outlined
                      : Icons.schedule_rounded,
                  size: 18,
                  color: color,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${shortDate(s, fund.date)} · ${fund.description}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  money(fund.amount),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (fund.isPaid) ...[
              BudgetBar(used: fund.used, budget: fund.amount),
              const SizedBox(height: 5),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  status,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (fund.isPaid && fund.used > 0)
                  Text(
                    s.pantryFundOf(money(fund.used), money(fund.amount)),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                if (trips > 0)
                  Text(
                    s.pantryFundTrips(trips),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                if (isNext)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.mintGreen.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      s.pantryNext,
                      style: TextStyle(
                        color: AppColors.mintGreen,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  final PantryTrip trip;
  final VoidCallback onTap;
  const _TripCard({required this.trip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final Strings s = context.watch<SettingsProvider>().strings;
    final pantry = context.read<PantryProvider>();
    final place = pantry.place(trip.placeId)?.name ?? '—';
    final amount = trip.isClosed ? trip.total : trip.budget;

    return PantryCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.primaryPurple.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              trip.isClosed
                  ? Icons.receipt_long_rounded
                  : Icons.shopping_cart_outlined,
              color: AppColors.lightPurple,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TripStatusChip(status: trip.status),
                    Text(
                      shortDate(s, trip.date),
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                money(amount),
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (trip.overage > 0.004)
                Text(
                  '+${money(trip.overage)}',
                  style: TextStyle(color: AppColors.expenseRed, fontSize: 12),
                ),
              if (!trip.isClosed && !pantry.hasFund(trip))
                Text(
                  s.pantryNoFund,
                  style: TextStyle(color: AppColors.expenseRed, fontSize: 12),
                )
              else if (!trip.isClosed && pantry.adjustmentOf(trip.id!) != null)
                const Icon(
                  Icons.sync_alt_rounded,
                  size: 16,
                  color: Colors.orangeAccent,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
