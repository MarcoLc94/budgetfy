import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/pantry_strings.dart';
import '../../models/pantry.dart';
import '../../providers/finance_provider.dart';
import '../../providers/pantry_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/pantry_service.dart';
import 'pantry_widgets.dart';
import 'product_sheet.dart';
import '../../widgets/cloud/cloud_account.dart';

/// Una despensa en sus tres estados:
/// - Creada: lista con precios estimados (o reales si ya los sabes).
/// - Surtiendo: en el súper, cada producto se surte con su cantidad y su
///   precio real; se pueden agregar productos que no estaban en la lista.
/// - Cerrada: ticket virtual de solo lectura.
class TripScreen extends StatefulWidget {
  final int tripId;

  /// Al crearla se ofrecen los básicos que tocan.
  final bool offerSuggestions;

  const TripScreen({
    super.key,
    required this.tripId,
    this.offerSuggestions = false,
  });

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  List<PantryItem> _items = [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (widget.offerSuggestions && mounted) _offerSuggestions();
    });
  }

  Future<void> _load() async {
    final items = await PantryService.getItems(widget.tripId);
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  PantryTrip? get _trip {
    for (final t in context.read<PantryProvider>().trips) {
      if (t.id == widget.tripId) return t;
    }
    return null;
  }

  Strings get _s => context.read<SettingsProvider>().strings;

  Future<void> _save(PantryItem item) async {
    await PantryService.saveItem(item);
    await _load();
  }

  Future<void> _remove(PantryItem item) async {
    setState(() => _items.removeWhere((i) => i.id == item.id));
    await PantryService.deleteItem(item);
    await _load();
  }

  // ─── Agregar ───────────────────────────────────────────────────────────────

  Future<void> _addProduct(PantryProduct p) async {
    final trip = _trip;
    if (trip == null) return;
    final existing = _items.where((i) => i.productId == p.id).firstOrNull;
    if (existing != null) return _editItem(existing);
    final shopping = trip.status == TripStatus.shopping;
    final r = await showQtyPriceSheet(
      context,
      product: p,
      title: shopping ? _s.pantryPick : _s.pantryAddProduct,
      qtyLabel: shopping ? _s.pantryQtyBought : _s.pantryQty,
      qty: p.usualQty,
      price: p.price,
      // En el súper lo normal es ver el precio real en el anaquel.
      real: shopping,
      confirmLabel: shopping ? _s.pantryPick : _s.add,
      askExpiry: shopping && _pantry.isPerishable(p),
      expiry: _pantry.suggestedExpiry(p, trip.date),
    );
    if (r == null) return;
    await _save(
      PantryItem(
        tripId: trip.id!,
        productId: p.id!,
        plannedQty: shopping ? 0 : r.qty,
        price: r.price,
        priceIsReal: r.real,
        bought: shopping,
        boughtQty: shopping ? r.qty : 0,
        expiresOn: shopping ? r.expiry : null,
      ),
    );
  }

  PantryProvider get _pantry => context.read<PantryProvider>();

  /// Caducidad con la que se surte: la ya puesta o la sugerida.
  DateTime? _expiryFor(PantryItem item, PantryProduct? p, PantryTrip trip) =>
      item.expiresOn ??
      (p == null ? null : _pantry.suggestedExpiry(p, trip.date));

  Future<void> _createProduct(String name) async {
    final p = await showProductSheet(context, initialName: name);
    if (p != null && mounted) await _addProduct(p);
  }

  Future<void> _offerSuggestions() async {
    final trip = _trip;
    if (trip == null) return;
    final pantry = context.read<PantryProvider>();
    final inList = _items.map((i) => i.productId).toSet();
    final list =
        pantry
            .suggestionsFor(trip.date)
            .where((x) => !inList.contains(x.product.id))
            .toList();
    if (list.isEmpty) return;
    final picked = await showModalBottomSheet<List<(PantrySuggestion, double)>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SuggestionsSheet(suggestions: list),
    );
    if (picked == null || picked.isEmpty) return;
    for (final (sug, qty) in picked) {
      await PantryService.saveItem(
        PantryItem(
          tripId: trip.id!,
          productId: sug.product.id!,
          plannedQty: qty,
          price: sug.product.price,
        ),
      );
    }
    await _load();
  }

  // ─── Editar / surtir ───────────────────────────────────────────────────────

  Future<void> _editItem(PantryItem item) async {
    final trip = _trip;
    final p = context.read<PantryProvider>().product(item.productId);
    if (trip == null || p == null || trip.isClosed) return;
    final shopping = trip.status == TripStatus.shopping;
    final r = await showQtyPriceSheet(
      context,
      product: p,
      title: shopping ? _s.pantryPick : _s.pantryAddProduct,
      qtyLabel: shopping ? _s.pantryQtyBought : _s.pantryQty,
      qty:
          shopping
              ? (item.bought ? item.boughtQty : item.plannedQty)
              : item.plannedQty,
      price: item.price,
      real:
          shopping ? (item.bought ? item.priceIsReal : true) : item.priceIsReal,
      confirmLabel: shopping ? _s.pantryPick : _s.save,
      askExpiry: shopping && _pantry.isPerishable(p),
      expiry: _expiryFor(item, p, trip),
      removeLabel: shopping && item.bought ? _s.pantryUnpick : _s.delete,
      onRemove:
          () =>
              shopping && item.bought && item.plannedQty > 0
                  ? _save(item.copyWith(bought: false, boughtQty: 0))
                  : _remove(item),
    );
    if (r == null) return;
    await _save(
      shopping
          ? item.copyWith(
            bought: true,
            boughtQty: r.qty,
            price: r.price,
            priceIsReal: r.real,
            expiresOn: r.expiry,
            clearExpiry: r.expiry == null,
          )
          : item.copyWith(
            plannedQty: r.qty,
            price: r.price,
            priceIsReal: r.real,
          ),
    );
  }

  /// Palomear rápido: surte lo planeado con el precio que ya tenía.
  Future<void> _togglePicked(PantryItem item) async {
    // Lo agregado en el súper (no estaba en la lista) se quita del todo.
    if (item.bought && item.plannedQty <= 0) return _remove(item);
    await _save(
      item.bought
          ? item.copyWith(bought: false, boughtQty: 0)
          : item.copyWith(
            bought: true,
            boughtQty: item.plannedQty,
            expiresOn: _expiryFor(
              item,
              _pantry.product(item.productId),
              _trip!,
            ),
          ),
    );
  }

  // ─── Estado ────────────────────────────────────────────────────────────────

  Future<void> _setShopping(bool shopping) async {
    final pantry = context.read<PantryProvider>();
    shopping
        ? await pantry.startShopping(widget.tripId)
        : await pantry.backToPlanning(widget.tripId);
  }

  Future<void> _close() async {
    final trip = _trip;
    if (trip == null || _busy) return;
    final pantry = context.read<PantryProvider>();
    final finance = context.read<FinanceProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final s = _s;
    final place = pantry.place(trip.placeId)?.name ?? '';
    final picked = _items.where((i) => i.bought && i.boughtQty > 0).toList();
    final missing = _items.length - picked.length;
    final total = picked.fold(0.0, (a, i) => a + i.boughtSubtotal);
    // Lo que el fondo puede cubrir: lo apartado aquí + lo que le quede libre.
    final canCover = trip.budget + (pantry.fund(trip.fundTxId)?.free ?? 0);
    final overage = total - canCover;
    final left = trip.budget - total;
    final estimated = picked.where((i) => !i.priceIsReal).length;

    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: AppColors.surfaceBg,
            title: Text(
              s.pantryCloseTitle(place),
              style: TextStyle(color: AppColors.textPrimary),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  money(total),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                _note(s.pantryCloseBody(picked.length, missing)),
                if (estimated > 0) _note(s.pantryEstimatedLeft(estimated)),
                if (overage > 0.004)
                  _note(
                    s.pantryOverageNote(money(overage)),
                    color: AppColors.expenseRed,
                  )
                else if (left > 0.004)
                  _note(
                    s.pantryLeftNote(money(left)),
                    color: AppColors.mintGreen,
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(s.cancel),
              ),
              FilledButton(
                onPressed:
                    picked.isEmpty ? null : () => Navigator.pop(ctx, true),
                child: Text(s.pantryClose),
              ),
            ],
          ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    final done = await pantry.closeTrip(
      trip.id!,
      overageDescription: '${s.pantryOverageDesc} · $place',
    );
    // Puede haberse creado el gasto de excedente.
    await finance.loadYear(finance.year);
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(
      SnackBar(content: Text(done ? s.pantryClosedOk : s.pantryAlreadyClosed)),
    );
  }

  Widget _note(String t, {Color? color}) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      t,
      style: TextStyle(color: color ?? AppColors.textSecondary, fontSize: 13.5),
    ),
  );

  Future<void> _delete() async {
    final pantry = context.read<PantryProvider>();
    final finance = context.read<FinanceProvider>();
    final navigator = Navigator.of(context);
    final s = _s;
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: AppColors.surfaceBg,
            title: Text(
              s.pantryDeleteTrip,
              style: TextStyle(color: AppColors.textPrimary),
            ),
            content: Text(
              s.pantryDeleteTripBody,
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
    await pantry.deleteTrip(widget.tripId);
    await finance.loadYear(finance.year);
  }

  Future<void> _editTrip(PantryTrip trip) async {
    final pantry = context.read<PantryProvider>();
    final s = _s;
    // Fondos elegibles: el actual (si sigue pagado) y el próximo disponible.
    final next = pantry.nextFund;
    final funds = [
      for (final f in pantry.funds)
        if (f.isPaid && (f.txId == trip.fundTxId || f.txId == next?.txId)) f,
    ];
    var fundId =
        funds.any((f) => f.txId == trip.fundTxId)
            ? trip.fundTxId
            : (funds.isEmpty ? null : funds.first.txId);
    double maxFor(int? id) {
      final f = funds.where((f) => f.txId == id).firstOrNull;
      if (f == null) return 0;
      return f.free + (id == trip.fundTxId ? trip.budget : 0);
    }

    final ctrl = TextEditingController(
      text: formatQty(fundId == trip.fundTxId ? trip.budget : maxFor(fundId)),
    );
    var date = trip.date;
    final result = await showDialog<(double, DateTime, int)>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder: (ctx, setLocal) {
              final max = maxFor(fundId);
              return AlertDialog(
                backgroundColor: AppColors.surfaceBg,
                title: Text(
                  s.pantryEditTrip,
                  style: TextStyle(color: AppColors.textPrimary),
                ),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (funds.isEmpty)
                        Text(
                          s.pantryNoFundToAssign,
                          style: TextStyle(color: AppColors.expenseRed),
                        )
                      else
                        DropdownButtonFormField<int>(
                          initialValue: fundId,
                          isExpanded: true,
                          dropdownColor: AppColors.surfaceBg,
                          style: TextStyle(color: AppColors.textPrimary),
                          decoration: InputDecoration(labelText: s.pantryFund),
                          items: [
                            for (final f in funds)
                              DropdownMenuItem(
                                value: f.txId,
                                child: Text(
                                  '${f.description} · ${money(f.amount)}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged:
                              (id) => setLocal(() {
                                fundId = id;
                                ctrl.text = formatQty(maxFor(id));
                              }),
                        ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: ctrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: numberInput,
                        style: TextStyle(color: AppColors.textPrimary),
                        decoration: InputDecoration(
                          labelText: s.pantryBudgetHere,
                          prefixText: '\$ ',
                          helperText: s.pantryBudgetMax(money(max)),
                          helperMaxLines: 2,
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.event_rounded),
                        label: Text(shortDate(s, date)),
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: ctx,
                            initialDate: date,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2100),
                          );
                          if (d != null) setLocal(() => date = d);
                        },
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(s.cancel),
                  ),
                  FilledButton(
                    onPressed:
                        fundId == null
                            ? null
                            : () {
                              final v = parseNum(ctrl.text);
                              if (v == null || v <= 0 || v > max + 0.004) {
                                return;
                              }
                              Navigator.pop(ctx, (v, date, fundId!));
                            },
                    child: Text(s.save),
                  ),
                ],
              );
            },
          ),
    );
    ctrl.dispose();
    if (result == null) return;
    await pantry.updateTrip(
      trip.id!,
      budget: result.$1,
      date: result.$2,
      fundTxId: result.$3,
    );
  }

  // ─── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final pantry = context.watch<PantryProvider>();
    final trip = _trip;
    if (trip == null) {
      return Scaffold(
        backgroundColor: AppColors.darkBg,
        appBar: pantryAppBar(context, s.pantry),
      );
    }
    final place = pantry.place(trip.placeId)?.name ?? '—';
    final shopping = trip.status == TripStatus.shopping;

    return Scaffold(
      backgroundColor: AppColors.darkBg,
      appBar: pantryAppBar(
        context,
        trip.isClosed ? '${s.pantryTicket} · $place' : place,
        actions: [
          // Compartir con colaboradores: requiere cuenta (llega en la siguiente versión).
          IconButton(
            tooltip: s.cloudShareTooltip,
            icon: Icon(
              Icons.group_add_outlined,
              color: AppColors.textSecondary.withValues(alpha: 0.5),
            ),
            onPressed: () {
              if (!cloudLinked(context)) {
                requireCloudAccount(context, message: s.cloudRequiredShare);
                return;
              }
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(s.cloudSoon)));
            },
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert_rounded, color: AppColors.textPrimary),
            color: AppColors.surfaceBg,
            onSelected: (v) {
              if (v == 'edit') _editTrip(trip);
              if (v == 'plan') _setShopping(false);
              if (v == 'delete') _delete();
            },
            itemBuilder:
                (_) => [
                  if (!trip.isClosed)
                    PopupMenuItem(value: 'edit', child: Text(s.pantryEditTrip)),
                  if (shopping)
                    PopupMenuItem(
                      value: 'plan',
                      child: Text(s.pantryBackToPlan),
                    ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      s.pantryDeleteTrip,
                      style: TextStyle(color: AppColors.expenseRed),
                    ),
                  ),
                ],
          ),
        ],
      ),
      body:
          _loading
              ? const Center(child: CircularProgressIndicator())
              : trip.isClosed
              ? _Ticket(trip: trip, items: _items)
              : _buildOpen(s, pantry, trip),
      bottomNavigationBar:
          trip.isClosed || _loading
              ? null
              : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    height: 52,
                    child:
                        shopping
                            ? FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.mintGreen,
                                foregroundColor: Colors.black,
                              ),
                              onPressed:
                                  _busy || !pantry.hasFund(trip)
                                      ? null
                                      : _close,
                              icon: const Icon(Icons.point_of_sale_rounded),
                              label: Text(s.pantryClose),
                            )
                            : FilledButton.icon(
                              onPressed:
                                  _items.isEmpty
                                      ? null
                                      : () => _setShopping(true),
                              icon: const Icon(
                                Icons.shopping_cart_checkout_rounded,
                              ),
                              label: Text(s.pantryStartShopping),
                            ),
                  ),
                ),
              ),
    );
  }

  Widget _buildOpen(Strings s, PantryProvider pantry, PantryTrip trip) {
    final shopping = trip.status == TripStatus.shopping;
    final listTotal = _items.fold(0.0, (a, i) => a + i.plannedSubtotal);
    final cartTotal = _items.fold(0.0, (a, i) => a + i.boughtSubtotal);
    final shown = shopping ? cartTotal : listTotal;
    final diff = trip.budget - shown;
    // En el súper: primero lo que falta, al final lo ya surtido.
    final items = [..._items];
    if (shopping) {
      items.sort((a, b) => (a.bought ? 1 : 0).compareTo(b.bought ? 1 : 0));
    }

    final adjustment = pantry.adjustmentOf(trip.id!);
    final noFund = !pantry.hasFund(trip);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        if (noFund)
          _Notice(
            color: AppColors.expenseRed,
            icon: Icons.money_off_rounded,
            text: s.pantryNoFundNotice,
            action: s.pantryAssignFund,
            onAction: () => _editTrip(trip),
          ),
        if (adjustment != null && !noFund)
          _Notice(
            color: Colors.orangeAccent,
            icon: Icons.sync_alt_rounded,
            text: s.pantryAdjusted(
              money(adjustment.from),
              money(adjustment.to),
            ),
            action: s.pantryOk,
            onAction: () => pantry.dismissAdjustment(trip.id!),
          ),
        PantryCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TripStatusChip(status: trip.status),
                  Text(
                    shortDate(s, trip.date),
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                  Text(
                    '${s.pantryBudget}: ${money(trip.budget)}',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                shopping ? s.pantryCartTotal : s.pantryListTotal,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              Text(
                money(shown),
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              BudgetBar(used: shown, budget: trip.budget),
              const SizedBox(height: 6),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    diff < -0.004
                        ? s.pantryOver(money(-diff))
                        : s.pantryLeft(money(diff)),
                    style: TextStyle(
                      color:
                          diff < -0.004
                              ? AppColors.expenseRed
                              : AppColors.mintGreen,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (shopping)
                    Text(
                      '${s.pantryListTotal}: ${money(listTotal)}',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        CreatableField<PantryProduct>(
          options: pantry.products,
          label: (p) => p.name,
          subtitle:
              (p) =>
                  '${money(p.price)} / ${p.unit.symbol}'
                  '${p.isBasic ? ' · ${s.pantryEveryDays(p.cycleDays)}' : ''}',
          hint: s.pantrySearchProduct,
          icon: Icons.add_shopping_cart_rounded,
          clearOnSelect: true,
          onSelected: _addProduct,
          onCreate: _createProduct,
        ),
        if (!shopping &&
            pantry
                .suggestionsFor(trip.date)
                .any((x) => !_items.any((i) => i.productId == x.product.id)))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _offerSuggestions,
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(s.pantrySuggestTitle),
            ),
          ),
        const SizedBox(height: 8),
        if (_items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Text(
                s.pantryEmptyList,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          ),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Dismissible(
              key: ValueKey('item-${item.id}'),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                decoration: BoxDecoration(
                  color: AppColors.expenseRed.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(Icons.delete_outline, color: AppColors.expenseRed),
              ),
              onDismissed: (_) => _remove(item),
              child: _ItemCard(
                item: item,
                product: pantry.product(item.productId),
                shopping: shopping,
                inStock: pantry.stockOf(item.productId),
                onTap: () => _editItem(item),
                onToggle: shopping ? () => _togglePicked(item) : null,
              ),
            ),
          ),
      ],
    );
  }
}

class TripStatusChip extends StatelessWidget {
  final TripStatus status;
  const TripStatusChip({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final color = switch (status) {
      TripStatus.created => AppColors.lightPurple,
      TripStatus.shopping => Colors.orangeAccent,
      TripStatus.closed => AppColors.mintGreen,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        s.statusLabel(status),
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  final PantryItem item;
  final PantryProduct? product;
  final bool shopping;
  final double inStock;
  final VoidCallback onTap;
  final VoidCallback? onToggle;

  const _ItemCard({
    required this.item,
    required this.product,
    required this.shopping,
    required this.inStock,
    required this.onTap,
    this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final unit = product?.unit.symbol ?? '';
    final picked = shopping && item.bought;
    final qty = picked ? item.boughtQty : item.plannedQty;
    final subtotal = picked ? item.boughtSubtotal : item.plannedSubtotal;
    final planned =
        item.plannedQty > 0 && picked && item.boughtQty != item.plannedQty;

    return PantryCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(6, 10, 14, 10),
      borderColor: picked ? AppColors.mintGreen.withValues(alpha: 0.5) : null,
      child: Row(
        children: [
          if (onToggle != null)
            Checkbox(
              value: item.bought,
              onChanged: (_) => onToggle!(),
              activeColor: AppColors.mintGreen,
              checkColor: Colors.black,
            )
          else
            const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product?.name ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    decoration: picked ? TextDecoration.lineThrough : null,
                    decorationColor: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${formatQty(qty)} $unit × ${money(item.price)}',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    PriceKindTag(real: item.priceIsReal),
                    if (item.bought && item.expiresOn != null)
                      ExpiryTag(date: item.expiresOn!),
                    if (planned)
                      Text(
                        '(${formatQty(item.plannedQty)} $unit)',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
                if (!shopping && inStock > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      s.pantryYouHave('${formatQty(inStock)} $unit'),
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            money(subtotal),
            style: TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }
}

/// Ticket virtual de una despensa cerrada.
class _Ticket extends StatelessWidget {
  final PantryTrip trip;
  final List<PantryItem> items;
  const _Ticket({required this.trip, required this.items});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final pantry = context.watch<PantryProvider>();
    final bought = items.where((i) => i.bought && i.boughtQty > 0).toList();
    final missing = items.where((i) => !(i.bought && i.boughtQty > 0)).toList();
    final left = trip.budget - trip.total;

    Widget row(String a, String b, {Color? color, bool bold = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  a,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
              Text(
                b,
                style: TextStyle(
                  color: color ?? AppColors.textPrimary,
                  fontWeight: bold ? FontWeight.bold : FontWeight.w500,
                  fontSize: bold ? 18 : 14,
                ),
              ),
            ],
          ),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        PantryCard(
          child: Column(
            children: [
              Row(
                children: [
                  const TripStatusChip(status: TripStatus.closed),
                  const Spacer(),
                  Text(
                    shortDate(s, trip.date),
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              row('Total', money(trip.total), bold: true),
              row(s.pantryBudget, money(trip.budget)),
              if (trip.overage > 0.004)
                row(
                  s.pantryOverageDesc,
                  money(trip.overage),
                  color: AppColors.expenseRed,
                )
              else if (left > 0.004)
                row(s.pantryReturned, money(left), color: AppColors.mintGreen),
            ],
          ),
        ),
        SectionTitle('${s.pantryPicked} · ${bought.length}'),
        for (final i in bought)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _TicketLine(item: i, product: pantry.product(i.productId)),
          ),
        if (missing.isNotEmpty) ...[
          SectionTitle('${s.pantryNotPicked} · ${missing.length}'),
          for (final i in missing)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: Text(
                '${pantry.product(i.productId)?.name ?? '—'} · '
                '${formatQty(i.plannedQty)} ${pantry.product(i.productId)?.unit.symbol ?? ''}',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: AppColors.textSecondary,
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _TicketLine extends StatelessWidget {
  final PantryItem item;
  final PantryProduct? product;
  const _TicketLine({required this.item, required this.product});

  @override
  Widget build(BuildContext context) {
    return PantryCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product?.name ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${formatQty(item.boughtQty)} ${product?.unit.symbol ?? ''}'
                      ' × ${money(item.price)}',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    PriceKindTag(real: item.priceIsReal),
                    if (item.bought && item.expiresOn != null)
                      ExpiryTag(date: item.expiresOn!),
                  ],
                ),
              ],
            ),
          ),
          Text(
            money(item.boughtSubtotal),
            style: TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

/// Básicos sugeridos con interruptor para dejarlos o quitarlos.
class _SuggestionsSheet extends StatefulWidget {
  final List<PantrySuggestion> suggestions;
  const _SuggestionsSheet({required this.suggestions});

  @override
  State<_SuggestionsSheet> createState() => _SuggestionsSheetState();
}

class _SuggestionsSheetState extends State<_SuggestionsSheet> {
  late final Map<int, bool> _on = {
    for (final x in widget.suggestions) x.product.id!: x.suggestedQty > 0,
  };

  double _qty(PantrySuggestion x) =>
      x.suggestedQty > 0 ? x.suggestedQty : x.product.usualQty;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final n = _on.values.where((v) => v).length;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Text(
                s.pantrySuggestTitle,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                s.pantrySuggestBody,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final x in widget.suggestions)
                    SwitchListTile(
                      value: _on[x.product.id!]!,
                      onChanged: (v) => setState(() => _on[x.product.id!] = v),
                      title: Text(
                        '${x.product.name} · ${formatQty(_qty(x))} ${x.product.unit.symbol}',
                        style: TextStyle(color: AppColors.textPrimary),
                      ),
                      subtitle: Text(
                        [
                          if (x.inStock > 0)
                            s.pantryYouHave(
                              '${formatQty(x.inStock)} ${x.product.unit.symbol}',
                            ),
                          x.lastBought == null
                              ? s.pantryNeverBought
                              : s.pantryLastBought(shortDate(s, x.lastBought!)),
                        ].join(' · '),
                        style: TextStyle(
                          color:
                              x.inStock > 0
                                  ? Colors.orangeAccent
                                  : AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(s.pantrySkip),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed:
                        n == 0
                            ? null
                            : () => Navigator.pop(context, [
                              for (final x in widget.suggestions)
                                if (_on[x.product.id!]!) (x, _qty(x)),
                            ]),
                    child: Text(s.pantryAddN(n)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Aviso con un botón (fondo cambiado o sin fondo).
class _Notice extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String text;
  final String action;
  final VoidCallback onAction;

  const _Notice({
    required this.color,
    required this.icon,
    required this.text,
    required this.action,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            TextButton(onPressed: onAction, child: Text(action)),
          ],
        ),
      ),
    );
  }
}
