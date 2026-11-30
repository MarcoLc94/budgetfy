import '../models/pantry.dart';
import 'app_strings.dart';

/// Textos del módulo Despensa.
extension PantryStrings on Strings {
  String _t(String es, String en) => isEn ? en : es;

  String get pantryLocked => _t(
    'Sus gastos pagados son el dinero del módulo Despensa',
    'Its paid expenses are the money of the Groceries module',
  );
  String get pantry => _t('Despensa', 'Groceries');
  String get pantryFree =>
      _t('Disponible para despensa', 'Available for groceries');
  String get pantryReserved =>
      _t('Apartado en despensas abiertas', 'Reserved in open lists');
  String get pantrySpentMonth => _t('Gastado este mes', 'Spent this month');
  String get pantryWasteMonth => _t('Merma este mes', 'Waste this month');
  String get pantryPendingFunds =>
      _t('Por recibir (pendiente de pago)', 'Upcoming (not paid yet)');
  String pantryNoFundsHint(String cat) => _t(
    'Registra en Presupuesto un gasto con el concepto "$cat" y márcalo como pagado: ese dinero aparecerá aquí.',
    'Add an expense with the "$cat" category in Budget and mark it as paid: that money will show up here.',
  );
  String get pantryNew => _t('Nueva despensa', 'New grocery list');
  String get pantryOpen => _t('Despensas abiertas', 'Open lists');
  String get pantryTickets => _t('Tickets', 'Receipts');
  String get pantryNoTrips =>
      _t('Aún no tienes despensas', 'No grocery lists yet');
  String get pantryInventory => _t('Mi despensa', 'My pantry');
  String get pantryPrices => _t('¿Dónde conviene?', 'Best prices');
  String get pantryProducts => _t('Productos', 'Products');
  String get pantryPlace => _t('Lugar de compra', 'Store');
  String get pantryPlaceHint => _t(
    'Escribe y da enter para crearlo',
    'Type and press enter to create it',
  );
  String pantryCreate(String name) => _t('Crear "$name"', 'Create "$name"');
  String get pantryFund => _t('Fondo', 'Fund');
  String pantryFundFree(String m) => _t('$m libres', '$m free');
  String get pantryBudgetHere =>
      _t('Presupuesto para este lugar', 'Budget for this store');
  String pantryBudgetMax(String m) => _t('Máximo $m', 'Up to $m');
  String get pantryBudgetInvalid => _t(
    'Monto inválido o mayor a lo libre del fondo',
    'Invalid amount or more than the fund has free',
  );
  String get date => _t('Fecha', 'Date');
  String get pantryCreateTrip => _t('Crear despensa', 'Create list');

  String statusLabel(TripStatus st) => switch (st) {
    TripStatus.created => _t('Creada', 'Created'),
    TripStatus.shopping => _t('Surtiendo', 'Shopping'),
    TripStatus.closed => _t('Cerrada', 'Closed'),
  };

  String get pantryEstimated => _t('Estimado', 'Estimated');
  String get pantryReal => _t('Real', 'Real');
  String get pantryRealPrice => _t('Precio real', 'Real price');
  String get pantryUnitPrice => _t('Precio por unidad', 'Unit price');
  String get pantryQty => _t('Cantidad', 'Quantity');
  String get pantryQtyBought => _t('Cantidad surtida', 'Quantity picked');
  String get pantryAddProduct => _t('Agregar producto', 'Add product');
  String get pantrySearchProduct =>
      _t('Buscar o crear producto', 'Search or create product');
  String get pantryListTotal => _t('Total estimado', 'Estimated total');
  String get pantryCartTotal => _t('En el carrito', 'In the cart');
  String get pantryBudget => _t('Presupuesto', 'Budget');
  String pantryOver(String m) => _t('Te pasas por $m', 'Over by $m');
  String pantryLeft(String m) => _t('Te quedan $m', '$m left');
  String get pantryStartShopping => _t('Empezar a surtir', 'Start shopping');
  String get pantryBackToPlan => _t('Volver a planear', 'Back to planning');
  String get pantryClose => _t('Cerrar despensa y pagar', 'Close and pay');
  String get pantryPick => _t('Surtir', 'Pick');
  String get pantryPicked => _t('Surtido', 'Picked');
  String get pantryUnpick => _t('Quitar del carrito', 'Remove from cart');
  String get pantryEmptyList =>
      _t('Agrega productos a tu lista', 'Add products to your list');
  String get pantryEmptyCart =>
      _t('No has surtido ningún producto', 'You have not picked any product');
  String pantryCloseTitle(String place) =>
      _t('Cerrar despensa en $place', 'Close list at $place');
  String pantryCloseBody(int picked, int missing) => _t(
    '$picked productos surtidos.${missing > 0 ? ' $missing no se surtieron y quedarán fuera del ticket.' : ''}',
    '$picked products picked.${missing > 0 ? ' $missing were not picked and stay out of the receipt.' : ''}',
  );
  String pantryEstimatedLeft(int n) => _t(
    '$n con precio estimado (no cuentan para comparar precios).',
    '$n with an estimated price (not used to compare prices).',
  );
  String pantryOverageNote(String m) => _t(
    'El fondo no alcanza: se registrará un gasto pagado de $m por el excedente.',
    'The fund is not enough: a paid expense of $m will be added for the difference.',
  );
  String pantryLeftNote(String m) => _t(
    '$m regresan al fondo para tu siguiente despensa.',
    '$m go back to the fund for your next list.',
  );
  String get pantryClosedOk =>
      _t('Despensa cerrada. Ticket guardado.', 'List closed. Receipt saved.');
  String get pantryAlreadyClosed =>
      _t('Esta despensa ya estaba cerrada.', 'This list was already closed.');
  String get pantryOverageDesc =>
      _t('Despensa (excedente)', 'Groceries (overage)');
  String get pantryReturned => _t('Regresó al fondo', 'Back to the fund');
  String get pantryTicket => _t('Ticket', 'Receipt');
  String get pantryNotPicked => _t('No surtido', 'Not picked');
  String get pantryDeleteTrip => _t('Eliminar despensa', 'Delete list');
  String get pantryDeleteTripBody => _t(
    'Se libera lo apartado del fondo. Si ya estaba cerrada también se quitan su ticket, sus existencias y el gasto de excedente.',
    'The reserved money is released. If it was closed, its receipt, stock and overage expense are removed too.',
  );
  String get pantryEditTrip =>
      _t('Editar presupuesto y fecha', 'Edit budget and date');

  // Sugerencias
  String get pantrySuggestTitle => _t('Básicos que tocan', 'Basics due');
  String get pantrySuggestBody => _t(
    'Deja o quita los que quieras agregar a la lista.',
    'Keep or remove the ones you want to add.',
  );
  String pantryYouHave(String q) => _t('Aún tienes $q', 'You still have $q');
  String get pantryNeverBought => _t('Nunca comprado', 'Never bought');
  String pantryLastBought(String d) =>
      _t('Última compra: $d', 'Last bought: $d');
  String pantryAddN(int n) => _t('Agregar $n', 'Add $n');
  String get pantrySkip => _t('Ahora no', 'Not now');
  String pantryStillHave(String q) =>
      _t('Ojo: aún tienes $q en casa', 'Heads up: you still have $q at home');

  // Producto
  String get pantryNewProduct => _t('Nuevo producto', 'New product');
  String get pantryEditProduct => _t('Editar producto', 'Edit product');
  String get pantryName => _t('Nombre', 'Name');
  String get pantryUnit => _t('Unidad', 'Unit');
  String get pantryEstPrice =>
      _t('Precio estimado por unidad', 'Estimated unit price');
  String get pantryUsualQty => _t('Cantidad habitual', 'Usual quantity');
  String get pantryBasic => _t('Básico (canasta básica)', 'Basic (staple)');
  String get pantryBasicHint => _t(
    'Se sugiere en tus despensas cada cierto tiempo',
    'Suggested in your lists every so often',
  );
  String get pantryEvery => _t('Cada', 'Every');
  String get pantryDays => _t('días', 'days');
  String get pantryNotes => _t('Observaciones', 'Notes');
  String get pantryDuplicate => _t(
    'Ya existe un producto con ese nombre',
    'A product with that name already exists',
  );
  String get pantryInUse => _t(
    'No se puede eliminar: ya tiene compras registradas',
    'Cannot delete: it already has purchases',
  );
  String get pantryNoProducts => _t(
    'Aún no hay productos. Se crean al agregarlos a una despensa.',
    'No products yet. They are created when you add them to a list.',
  );
  String pantryEveryDays(int d) => _t('cada $d días', 'every $d days');

  // Inventario
  String get pantryInHome => _t('En casa', 'At home');
  String get pantryAssumedEmpty => _t('Se estima agotado', 'Probably used up');
  String get pantryAssumedEmptyHint => _t(
    'Ya se cumplió su ciclo. Si aún tienes, dilo.',
    'Its cycle is over. If you still have some, say so.',
  );
  String get pantryStillLeft => _t('Aún queda', 'Still have');
  String get pantryGone => _t('Se acabó', 'Used up');
  String get pantryUsed => _t('Ya se usó', 'Used');
  String get pantryWaste => _t('Merma', 'Waste');
  String get pantryWasteLong =>
      _t('Merma / se echó a perder', 'Waste / spoiled');
  String get pantryAll => _t('Todo', 'All');
  String get pantryHowMuch => _t('¿Cuánto?', 'How much?');
  String get pantryEmptyHome => _t(
    'Aquí aparecerá lo que compres al cerrar una despensa',
    'What you buy shows up here when you close a list',
  );
  String pantryRunsOut(String d) =>
      _t('Se agota aprox. $d', 'Runs out around $d');
  String pantryBoughtOn(String d) => _t('Comprado $d', 'Bought $d');

  // Precios
  String get pantryNoPrices => _t(
    'Cuando cierres despensas con precios reales aquí verás dónde conviene comprar cada producto.',
    'When you close lists with real prices you will see where each product is cheaper.',
  );
  String get pantryBest => _t('Más barato', 'Cheapest');
  String pantryTimes(int n) => _t(
    '$n ${n == 1 ? 'compra' : 'compras'}',
    '$n ${n == 1 ? 'purchase' : 'purchases'}',
  );
  String pantryAvgMin(String avg, String min) =>
      _t('Prom. $avg · mín. $min', 'Avg. $avg · min. $min');
  String get pantryLastPrice => _t('Último', 'Last');
  String get pantryPriceDiff => _t('Ahorras', 'You save');

  String unitName(PantryUnit u) => switch (u) {
    PantryUnit.piece => _t('Pieza', 'Piece'),
    PantryUnit.kg => _t('Kilogramo', 'Kilogram'),
    PantryUnit.g => _t('Gramo', 'Gram'),
    PantryUnit.l => _t('Litro', 'Liter'),
    PantryUnit.ml => _t('Mililitro', 'Milliliter'),
    PantryUnit.pack => _t('Paquete', 'Pack'),
  };
}
