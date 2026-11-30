import 'package:budgetfy/models/pantry.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/providers/pantry_provider.dart';
import 'package:budgetfy/services/database_service.dart';
import 'package:budgetfy/services/pantry_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

final day = DateTime(2026, 11, 15);

Future<int> addFund(double amount, {bool paid = true, DateTime? date}) async {
  final db = await DatabaseService.database;
  return db.insert(
    'transactions',
    Transaction(
      description: 'Despensa quincena',
      amount: amount,
      isIncome: false,
      date: date ?? day,
      category: kPantryCategory,
      isPaid: paid,
    ).toMap(),
  );
}

Future<double> pantryExpenses() async {
  final db = await DatabaseService.database;
  final r = await db.rawQuery(
    "SELECT COALESCE(SUM(amount),0) AS s, COUNT(*) AS n FROM transactions "
    "WHERE category = 'Despensa'",
  );
  return (r.first['s'] as num).toDouble();
}

Future<int> txCount() async {
  final db = await DatabaseService.database;
  final r = await db.rawQuery('SELECT COUNT(*) AS n FROM transactions');
  return r.first['n'] as int;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  DatabaseService.fileName = 't_pantry.db';

  late PantryProvider pantry;
  late PantryProduct huevo;
  late PantryProduct pollo;
  late PantryPlace walmart;

  setUp(() async {
    await DatabaseService.closeForTest();
    await databaseFactory.deleteDatabase(
      join(await getDatabasesPath(), DatabaseService.fileName),
    );
    pantry = PantryProvider()..clock = () => day;
    huevo = await PantryService.saveProduct(
      const PantryProduct(
        name: 'Huevo',
        price: 2.5,
        usualQty: 30,
        isBasic: true,
        cycleDays: 7,
      ),
    );
    pollo = await PantryService.saveProduct(
      const PantryProduct(name: 'Pollo', unit: PantryUnit.kg, price: 90),
    );
    walmart = await PantryService.placeNamed('Walmart');
  });

  tearDown(DatabaseService.closeForTest);

  test('el lugar se reutiliza sin importar mayúsculas', () async {
    final again = await PantryService.placeNamed('  walmart ');
    expect(again.id, walmart.id);
    expect((await PantryService.getPlaces()).length, 1);
  });

  test('un fondo pendiente (dinero futuro) no se puede usar', () async {
    final fund = await addFund(3000, paid: false);
    await pantry.load();
    expect(pantry.availableFunds, isEmpty);
    expect(pantry.pendingFunds.single.txId, fund);
    expect(
      () => PantryService.createTrip(
        PantryTrip(fundTxId: fund, placeId: walmart.id, budget: 500, date: day),
      ),
      throwsStateError,
    );
  });

  test('no se puede apartar más de lo libre del fondo', () async {
    final fund = await addFund(3000);
    await PantryService.createTrip(
      PantryTrip(fundTxId: fund, placeId: walmart.id, budget: 2000, date: day),
    );
    await pantry.load();
    expect(pantry.fund(fund)!.free, 1000);
    expect(
      () => PantryService.createTrip(
        PantryTrip(
          fundTxId: fund,
          placeId: walmart.id,
          budget: 1500,
          date: day,
        ),
      ),
      throwsStateError,
    );
  });

  test('cerrar: sin movimientos nuevos, lotes, precio real y sobrante '
      'regresa al fondo', () async {
    final fund = await addFund(3000);
    final trip = await PantryService.createTrip(
      PantryTrip(fundTxId: fund, placeId: walmart.id, budget: 2000, date: day),
    );
    await PantryService.saveItem(
      PantryItem(
        tripId: trip.id!,
        productId: huevo.id!,
        plannedQty: 30,
        price: 2.5,
        bought: true,
        boughtQty: 30,
        priceIsReal: true,
      ).copyWith(price: 2.8),
    );
    await PantryService.saveItem(
      PantryItem(
        tripId: trip.id!,
        productId: pollo.id!,
        plannedQty: 2,
        price: 90,
      ), // no se surtió
    );
    final before = await txCount();
    expect(await pantry.closeTrip(trip.id!, overageDescription: 'x'), isTrue);

    expect(await txCount(), before); // la compra no crea otro gasto
    final closed = pantry.trips.single;
    expect(closed.status, TripStatus.closed);
    expect(closed.total, 84);
    expect(closed.covered, 84);
    expect(pantry.fund(fund)!.free, 3000 - 84);
    expect(pantry.stockOf(huevo.id!), 30);
    expect(pantry.stockOf(pollo.id!), 0);
    expect(pantry.product(huevo.id!)!.price, 2.8);
    expect(pantry.product(pollo.id!)!.price, 90); // estimado: no cambia
  });

  test('cerrar dos veces no duplica nada', () async {
    final fund = await addFund(100);
    final trip = await PantryService.createTrip(
      PantryTrip(fundTxId: fund, placeId: walmart.id, budget: 100, date: day),
    );
    await PantryService.saveItem(
      PantryItem(
        tripId: trip.id!,
        productId: pollo.id!,
        plannedQty: 2,
        price: 90,
        bought: true,
        boughtQty: 2,
      ),
    );
    final results = await Future.wait([
      pantry.closeTrip(trip.id!, overageDescription: 'Despensa (excedente)'),
      pantry.closeTrip(trip.id!, overageDescription: 'Despensa (excedente)'),
    ]);
    expect(results.where((r) => r).length, 1);
    // Fondo 100 + un solo excedente de 80.
    expect(await pantryExpenses(), 180);
    expect(pantry.stockOf(pollo.id!), 2);
    expect(pantry.trips.single.overage, 80);
    // El excedente no aparece como un fondo nuevo.
    expect(pantry.funds.length, 1);
    expect(pantry.fund(fund)!.free, 0);
    expect(
      () => PantryService.saveItem(
        PantryItem(
          tripId: trip.id!,
          productId: huevo.id!,
          plannedQty: 1,
          price: 1,
        ),
      ),
      throwsStateError,
    );
  });

  test('borrar un ticket cerrado quita su excedente y sus lotes', () async {
    final fund = await addFund(100);
    final trip = await PantryService.createTrip(
      PantryTrip(fundTxId: fund, placeId: walmart.id, budget: 100, date: day),
    );
    await PantryService.saveItem(
      PantryItem(
        tripId: trip.id!,
        productId: pollo.id!,
        plannedQty: 2,
        price: 90,
        bought: true,
        boughtQty: 2,
      ),
    );
    await pantry.closeTrip(trip.id!, overageDescription: 'x');
    await pantry.deleteTrip(trip.id!);
    expect(await pantryExpenses(), 100);
    expect(pantry.stockOf(pollo.id!), 0);
    expect(pantry.fund(fund)!.free, 100);
  });

  group('despensa actual', () {
    Future<void> buy(PantryProduct p, double qty, DateTime date) async {
      final fund = await addFund(1000, date: date);
      final trip = await PantryService.createTrip(
        PantryTrip(
          fundTxId: fund,
          placeId: walmart.id,
          budget: 1000,
          date: date,
        ),
      );
      await PantryService.saveItem(
        PantryItem(
          tripId: trip.id!,
          productId: p.id!,
          plannedQty: qty,
          price: p.price,
          bought: true,
          boughtQty: qty,
        ),
      );
      await PantryService.closeTrip(trip.id!, overageDescription: 'x');
    }

    test('el básico se da por agotado al cumplirse su ciclo', () async {
      await buy(huevo, 30, DateTime(2026, 11, 10));
      pantry.clock = () => DateTime(2026, 11, 16);
      await pantry.load();
      expect(pantry.stockOf(huevo.id!), 30);
      pantry.clock = () => DateTime(2026, 11, 17); // 10 + 7
      await pantry.load();
      expect(pantry.stockOf(huevo.id!), 0);
      expect(pantry.assumedEmptyLots.length, 1);
      // "Aún queda" lo vuelve a contar.
      await pantry.keepLot(pantry.assumedEmptyLots.single.id!);
      expect(pantry.stockOf(huevo.id!), 30);
    });

    test(
      'usado y merma salen del lote más viejo; merma suma su valor',
      () async {
        await buy(pollo, 2, DateTime(2026, 11, 1));
        await buy(pollo, 1, DateTime(2026, 11, 10));
        await pantry.load();
        expect(pantry.stockOf(pollo.id!), 3);
        await pantry.consume(pollo.id!, PantryMoveKind.used, qty: 1.5);
        final lots = pantry.activeLots;
        expect(lots.first.remaining, 0.5);
        expect(lots.last.remaining, 1);
        await pantry.consume(pollo.id!, PantryMoveKind.waste); // todo
        expect(pantry.stockOf(pollo.id!), 0);
        expect(pantry.wasteInMonth(day), 1.5 * 90);
      },
    );

    test(
      'sugerencias: básicos que tocan y descuento de lo que queda',
      () async {
        await pantry.load();
        expect(pantry.suggestionsFor(day).single.product.name, 'Huevo');
        expect(pantry.suggestionsFor(day).single.suggestedQty, 30);

        await buy(huevo, 30, DateTime(2026, 11, 12));
        await pantry.load();
        await pantry.consume(huevo.id!, PantryMoveKind.used, qty: 20);
        // Aún no toca (12 + 7 = 19).
        expect(pantry.suggestionsFor(DateTime(2026, 11, 18)), isEmpty);
        // El 19 toca. El lote vence ese día, así que ya no se cuenta.
        final s = pantry.suggestionsFor(DateTime(2026, 11, 19)).single;
        expect(s.suggestedQty, 30);
        // Si se dijo "aún queda", sugiere solo lo que falta.
        await pantry.keepLot(pantry.lots.single.id!);
        expect(
          pantry.suggestionsFor(DateTime(2026, 11, 19)).single.suggestedQty,
          20,
        );
      },
    );
  });

  test('comparador: solo precios reales de tickets cerrados', () async {
    final soriana = await PantryService.placeNamed('Soriana');
    Future<void> ticket(PantryPlace place, double price, bool real) async {
      final fund = await addFund(500);
      final trip = await PantryService.createTrip(
        PantryTrip(fundTxId: fund, placeId: place.id, budget: 500, date: day),
      );
      await PantryService.saveItem(
        PantryItem(
          tripId: trip.id!,
          productId: pollo.id!,
          plannedQty: 1,
          price: price,
          priceIsReal: real,
          bought: true,
          boughtQty: 1,
        ),
      );
      await PantryService.closeTrip(trip.id!, overageDescription: 'x');
    }

    await ticket(walmart, 95, true);
    await ticket(walmart, 99, true);
    await ticket(soriana, 89, true);
    await ticket(soriana, 50, false); // estimado: no cuenta
    await pantry.load();
    final stats = pantry.pricesOf(pollo.id!);
    expect(stats.first.placeId, soriana.id);
    expect(stats.first.count, 1);
    expect(stats.last.last, 99);
    expect(stats.last.min, 95);
    expect(stats.last.avg, 97);
  });
}
