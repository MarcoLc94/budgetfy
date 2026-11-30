/// Modelos del módulo Despensa.
///
/// Flujo: un gasto pagado con categoría [kPantryCategory] es un *fondo*. Una
/// *despensa* ([PantryTrip]) toma parte de ese fondo para comprar en un lugar.
/// Al cerrarla se crea el ticket (sus [PantryItem] surtidos) y los *lotes*
/// ([PantryLot]) de lo que hay en casa. Las compras NO crean movimientos
/// nuevos: el dinero ya salió en el gasto del fondo. Solo si el ticket pasa
/// lo que el fondo puede cubrir se registra un gasto extra por la diferencia.
library;

/// Categoría canónica de los fondos de despensa.
const kPantryCategory = 'Despensa';

/// Unidades de medida. [decimals] = decimales permitidos al capturar.
enum PantryUnit {
  piece('pza', 0),
  kg('kg', 3),
  g('g', 0),
  l('L', 3),
  ml('ml', 0),
  pack('paq', 0);

  const PantryUnit(this.symbol, this.decimals);
  final String symbol;
  final int decimals;

  static PantryUnit parse(String? v) => PantryUnit.values.firstWhere(
    (u) => u.name == v,
    orElse: () => PantryUnit.piece,
  );

  /// Redondea a los decimales que admite la unidad.
  double round(double q) {
    final f = [1, 10, 100, 1000][decimals];
    return (q * f).round() / f;
  }
}

/// Muestra una cantidad sin ceros sobrantes: 2, 1.5, 0.25.
String formatQty(double q) {
  if (q == q.roundToDouble()) return q.toInt().toString();
  var s = q.toStringAsFixed(3);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  return s.endsWith('.') ? s.substring(0, s.length - 1) : s;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

class PantryPlace {
  final int id;
  final String name;
  const PantryPlace({required this.id, required this.name});

  factory PantryPlace.fromMap(Map<String, dynamic> m) =>
      PantryPlace(id: m['id'] as int, name: m['name'] as String);
}

class PantryProduct {
  final int? id;
  final String name;
  final PantryUnit unit;

  /// Último precio por unidad conocido (estimado o, tras una compra, real).
  final double price;

  /// Cantidad que se suele comprar (sugerida en la lista).
  final double usualQty;

  /// Producto de canasta básica: se sugiere cada [cycleDays] días.
  final bool isBasic;
  final int cycleDays;
  final String notes;

  const PantryProduct({
    this.id,
    required this.name,
    this.unit = PantryUnit.piece,
    this.price = 0,
    this.usualQty = 1,
    this.isBasic = false,
    this.cycleDays = 7,
    this.notes = '',
  });

  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'name': name.trim(),
    'unit': unit.name,
    'price': price,
    'usual_qty': usualQty,
    'is_basic': isBasic ? 1 : 0,
    'cycle_days': cycleDays,
    'notes': notes,
  };

  factory PantryProduct.fromMap(Map<String, dynamic> m) => PantryProduct(
    id: m['id'] as int?,
    name: m['name'] as String,
    unit: PantryUnit.parse(m['unit'] as String?),
    price: (m['price'] as num?)?.toDouble() ?? 0,
    usualQty: (m['usual_qty'] as num?)?.toDouble() ?? 1,
    isBasic: m['is_basic'] == 1,
    cycleDays: (m['cycle_days'] as int?) ?? 7,
    notes: (m['notes'] as String?) ?? '',
  );

  PantryProduct copyWith({
    String? name,
    PantryUnit? unit,
    double? price,
    double? usualQty,
    bool? isBasic,
    int? cycleDays,
    String? notes,
  }) => PantryProduct(
    id: id,
    name: name ?? this.name,
    unit: unit ?? this.unit,
    price: price ?? this.price,
    usualQty: usualQty ?? this.usualQty,
    isBasic: isBasic ?? this.isBasic,
    cycleDays: cycleDays ?? this.cycleDays,
    notes: notes ?? this.notes,
  );
}

/// Creada (lista con estimados) → Surtiendo (en el súper) → Cerrada (pagada,
/// con su ticket virtual).
enum TripStatus { created, shopping, closed }

class PantryTrip {
  final int? id;

  /// Movimiento (gasto pagado de categoría Despensa) del que sale el dinero.
  final int fundTxId;
  final int placeId;

  /// Monto del fondo apartado para esta despensa.
  final double budget;
  final DateTime date;
  final TripStatus status;

  /// Total del ticket al cerrar.
  final double total;

  /// Parte del total que pagó el fondo (el resto es excedente).
  final double covered;

  /// Gasto creado por el excedente (si lo hubo).
  final int? overageTxId;
  final DateTime? closedAt;

  const PantryTrip({
    this.id,
    required this.fundTxId,
    required this.placeId,
    required this.budget,
    required this.date,
    this.status = TripStatus.created,
    this.total = 0,
    this.covered = 0,
    this.overageTxId,
    this.closedAt,
  });

  bool get isClosed => status == TripStatus.closed;

  /// Lo que esta despensa ocupa del fondo: lo apartado mientras está abierta
  /// y lo realmente cubierto una vez cerrada.
  double get fundUse => isClosed ? covered : budget;

  double get overage =>
      isClosed ? (total - covered).clamp(0, double.infinity) : 0;

  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'fund_tx_id': fundTxId,
    'place_id': placeId,
    'budget': budget,
    'date': _day(date).toIso8601String(),
    'status': status.name,
    'total': total,
    'covered': covered,
    'overage_tx_id': overageTxId,
    'closed_at': closedAt?.toIso8601String(),
  };

  factory PantryTrip.fromMap(Map<String, dynamic> m) => PantryTrip(
    id: m['id'] as int?,
    fundTxId: m['fund_tx_id'] as int,
    placeId: m['place_id'] as int,
    budget: (m['budget'] as num).toDouble(),
    date: DateTime.parse(m['date'] as String),
    status: TripStatus.values.firstWhere(
      (s) => s.name == m['status'],
      orElse: () => TripStatus.created,
    ),
    total: (m['total'] as num?)?.toDouble() ?? 0,
    covered: (m['covered'] as num?)?.toDouble() ?? 0,
    overageTxId: m['overage_tx_id'] as int?,
    closedAt:
        m['closed_at'] == null
            ? null
            : DateTime.parse(m['closed_at'] as String),
  );
}

/// Renglón de una despensa. Mientras está creada solo cuenta lo planeado;
/// al surtir se registra lo que de verdad entró al carrito.
class PantryItem {
  final int? id;
  final int tripId;
  final int productId;
  final double plannedQty;

  /// Precio por unidad. [priceIsReal] distingue el estimado del real.
  final double price;
  final bool priceIsReal;

  /// Surtido (en el carrito) y cuánto.
  final bool bought;
  final double boughtQty;

  const PantryItem({
    this.id,
    required this.tripId,
    required this.productId,
    required this.plannedQty,
    required this.price,
    this.priceIsReal = false,
    this.bought = false,
    this.boughtQty = 0,
  });

  double get plannedSubtotal => plannedQty * price;
  double get boughtSubtotal => bought ? boughtQty * price : 0;

  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'trip_id': tripId,
    'product_id': productId,
    'planned_qty': plannedQty,
    'price': price,
    'price_is_real': priceIsReal ? 1 : 0,
    'bought': bought ? 1 : 0,
    'bought_qty': boughtQty,
  };

  factory PantryItem.fromMap(Map<String, dynamic> m) => PantryItem(
    id: m['id'] as int?,
    tripId: m['trip_id'] as int,
    productId: m['product_id'] as int,
    plannedQty: (m['planned_qty'] as num).toDouble(),
    price: (m['price'] as num).toDouble(),
    priceIsReal: m['price_is_real'] == 1,
    bought: m['bought'] == 1,
    boughtQty: (m['bought_qty'] as num?)?.toDouble() ?? 0,
  );

  PantryItem copyWith({
    double? plannedQty,
    double? price,
    bool? priceIsReal,
    bool? bought,
    double? boughtQty,
  }) => PantryItem(
    id: id,
    tripId: tripId,
    productId: productId,
    plannedQty: plannedQty ?? this.plannedQty,
    price: price ?? this.price,
    priceIsReal: priceIsReal ?? this.priceIsReal,
    bought: bought ?? this.bought,
    boughtQty: boughtQty ?? this.boughtQty,
  );
}

/// Lo que entró a casa en una compra. Los básicos se dan por agotados al
/// cumplirse su ciclo ([exhaustOn]); "aún queda" lo quita y el lote queda
/// hasta que se marque como usado.
class PantryLot {
  final int? id;
  final int productId;
  final int? tripId;
  final double qty;
  final double remaining;
  final double unitPrice;
  final DateTime boughtAt;
  final DateTime? exhaustOn;

  const PantryLot({
    this.id,
    required this.productId,
    this.tripId,
    required this.qty,
    required this.remaining,
    required this.unitPrice,
    required this.boughtAt,
    this.exhaustOn,
  });

  /// Ya llegó el día en que se estima agotado.
  bool isExpiredOn(DateTime today) =>
      exhaustOn != null && !_day(today).isBefore(_day(exhaustOn!));

  /// Lo que se considera que queda hoy.
  double remainingOn(DateTime today) => isExpiredOn(today) ? 0 : remaining;

  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'product_id': productId,
    'trip_id': tripId,
    'qty': qty,
    'remaining': remaining,
    'unit_price': unitPrice,
    'bought_at': _day(boughtAt).toIso8601String(),
    'exhaust_on': exhaustOn == null ? null : _day(exhaustOn!).toIso8601String(),
  };

  factory PantryLot.fromMap(Map<String, dynamic> m) => PantryLot(
    id: m['id'] as int?,
    productId: m['product_id'] as int,
    tripId: m['trip_id'] as int?,
    qty: (m['qty'] as num).toDouble(),
    remaining: (m['remaining'] as num).toDouble(),
    unitPrice: (m['unit_price'] as num).toDouble(),
    boughtAt: DateTime.parse(m['bought_at'] as String),
    exhaustOn:
        m['exhaust_on'] == null
            ? null
            : DateTime.parse(m['exhaust_on'] as String),
  );
}

/// Salida de la despensa: se usó o se echó a perder (merma).
enum PantryMoveKind { used, waste }

class PantryMove {
  final int? id;
  final int productId;
  final PantryMoveKind kind;
  final double qty;

  /// Valor de lo que salió (precio de compra × cantidad).
  final double value;
  final DateTime date;

  const PantryMove({
    this.id,
    required this.productId,
    required this.kind,
    required this.qty,
    required this.value,
    required this.date,
  });

  factory PantryMove.fromMap(Map<String, dynamic> m) => PantryMove(
    id: m['id'] as int?,
    productId: m['product_id'] as int,
    kind: m['kind'] == 'waste' ? PantryMoveKind.waste : PantryMoveKind.used,
    qty: (m['qty'] as num).toDouble(),
    value: (m['value'] as num).toDouble(),
    date: DateTime.parse(m['date'] as String),
  );
}

/// Fondo de despensa: un gasto de categoría Despensa y cuánto queda libre.
class PantryFund {
  final int txId;
  final String description;
  final double amount;
  final DateTime date;
  final bool isPaid;

  /// Lo apartado o gastado por despensas de este fondo.
  final double used;

  const PantryFund({
    required this.txId,
    required this.description,
    required this.amount,
    required this.date,
    required this.isPaid,
    required this.used,
  });

  double get free => (amount - used).clamp(0, double.infinity);
}

/// Precio real visto de un producto en un lugar (para comparar).
class PriceStat {
  final int productId;
  final int placeId;
  final double last;
  final double min;
  final double avg;
  final int count;
  final DateTime lastDate;

  const PriceStat({
    required this.productId,
    required this.placeId,
    required this.last,
    required this.min,
    required this.avg,
    required this.count,
    required this.lastDate,
  });
}
