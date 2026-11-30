import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/models/pantry.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/pantry_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/pantry/categories_screen.dart';
import 'package:budgetfy/screens/pantry/inventory_screen.dart';
import 'package:budgetfy/screens/pantry/products_screen.dart';
import 'package:budgetfy/screens/pantry/pantry_home.dart';
import 'package:budgetfy/screens/pantry/prices_screen.dart';
import 'package:budgetfy/screens/pantry/trip_screen.dart';
import 'package:budgetfy/services/database_service.dart';
import 'package:budgetfy/services/pantry_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

final today = DateTime.now();

/// Datos con nombres largos para forzar desbordes: un fondo, dos tickets
/// cerrados (con excedente y precios en dos lugares) y una despensa abierta
/// en estado Surtiendo.
Future<int> seed() async {
  final db = await DatabaseService.database;
  Future<int> fund(double amount) => db.insert(
    'transactions',
    Transaction(
      description: 'Despensa de la quincena de noviembre',
      amount: amount,
      isIncome: false,
      date: today,
      category: kPantryCategory,
    ).toMap(),
  );
  await db.insert(
    'transactions',
    Transaction(
      description: 'Despensa próxima quincena',
      amount: 3500,
      isIncome: false,
      date: today.add(const Duration(days: 10)),
      category: kPantryCategory,
      isPaid: false,
    ).toMap(),
  );
  final huevo = await PantryService.saveProduct(
    const PantryProduct(
      name: 'Huevo blanco San Juan cartón de 30 piezas',
      price: 89.5,
      isBasic: true,
      cycleDays: 7,
    ),
  );
  final proteinas = (await PantryService.getCategories()).firstWhere(
    (c) => c.name == 'Proteínas',
  );
  final marca = await PantryService.brandNamed('Bachoco Selección Especial');
  final pollo = await PantryService.saveProduct(
    PantryProduct(
      name: 'Pechuga de pollo',
      categoryId: proteinas.id,
      brandId: marca.id,
      unit: PantryUnit.kg,
      price: 129.9,
    ),
  );
  final a = await PantryService.placeNamed(
    'Walmart Supercenter Plaza Las Américas',
  );
  final b = await PantryService.placeNamed('Soriana');

  Future<int> trip(
    int place,
    double budget,
    List<(PantryProduct, double, double)> lines, {
    bool close = true,
  }) async {
    final f = await fund(budget);
    final t = await PantryService.createTrip(
      PantryTrip(fundTxId: f, placeId: place, budget: budget, date: today),
    );
    for (final (p, q, price) in lines) {
      await PantryService.saveItem(
        PantryItem(
          tripId: t.id!,
          productId: p.id!,
          plannedQty: q,
          price: price,
          priceIsReal: true,
          bought: close,
          boughtQty: close ? q : 0,
          expiresOn:
              close && p.id == pollo.id
                  ? today.add(const Duration(days: 2))
                  : null,
        ),
      );
    }
    if (close) {
      await PantryService.closeTrip(
        t.id!,
        overageDescription: 'Despensa (excedente)',
      );
    }
    return t.id!;
  }

  await trip(a.id, 100, [(huevo, 2, 89.5), (pollo, 1.25, 129.9)]);
  await trip(b.id, 1000, [(huevo, 1, 84), (pollo, 2, 119)]);
  final open = await trip(a.id, 1500, [
    (huevo, 1, 90),
    (pollo, 2.5, 130),
  ], close: false);
  await PantryService.setTripStatus(open, TripStatus.shopping);
  // Un ítem surtido para ver ambos estados.
  final items = await PantryService.getItems(open);
  await PantryService.saveItem(
    items.first.copyWith(bought: true, boughtQty: 1),
  );
  return open;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  DatabaseService.fileName = 't_pantry_layout.db';

  late PantryProvider pantry;
  late int openTrip;

  setUp(() async {
    await DatabaseService.closeForTest();
    await databaseFactory.deleteDatabase(
      join(await getDatabasesPath(), DatabaseService.fileName),
    );
    openTrip = await seed();
    pantry = PantryProvider();
    await pantry.load();
  });

  tearDown(DatabaseService.closeForTest);

  Future<void> pump(WidgetTester tester, Widget screen, double width) async {
    SharedPreferences.setMockInitialValues({});
    final st = SettingsProvider();
    await tester.runAsync(st.load);
    tester.view.physicalSize = Size(width, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: st),
          ChangeNotifierProvider(create: (_) => FinanceProvider()),
          ChangeNotifierProvider.value(value: pantry),
        ],
        child: MaterialApp(theme: AppTheme.dark, home: screen),
      ),
    );
    // Deja que terminen las lecturas de la BD (corren fuera del reloj falso).
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
  }

  for (final width in [320.0, 360.0]) {
    testWidgets('inicio de despensa sin desbordes a $width px', (tester) async {
      await pump(tester, const PantryHome(), width);
      expect(tester.takeException(), isNull);
      expect(find.text('Despensa'), findsWidgets);
      expect(find.textContaining('FONDOS ·'), findsOneWidget);
      expect(find.text('Pendiente de pago'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Surtiendo'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Surtiendo'), findsOneWidget);
    });

    testWidgets('despensa surtiendo sin desbordes a $width px', (tester) async {
      await pump(tester, TripScreen(tripId: openTrip), width);
      expect(tester.takeException(), isNull);
      expect(find.text('Cerrar despensa y pagar'), findsOneWidget);
      expect(find.text('En el carrito'), findsOneWidget);
    });

    testWidgets('ticket cerrado sin desbordes a $width px', (tester) async {
      final closed = pantry.closedTrips.firstWhere((t) => t.overage > 0);
      await pump(tester, TripScreen(tripId: closed.id!), width);
      expect(tester.takeException(), isNull);
      expect(find.text('Despensa (excedente)'), findsOneWidget);
    });

    testWidgets('mi despensa y precios sin desbordes a $width px', (
      tester,
    ) async {
      await pump(tester, const InventoryScreen(), width);
      expect(tester.takeException(), isNull);
      expect(find.text('Ya se usó'), findsWidgets);
      await pump(tester, const PricesScreen(), width);
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.emoji_events_rounded), findsWidgets);
    });

    testWidgets('productos y categorías sin desbordes a $width px', (
      tester,
    ) async {
      await pump(tester, const ProductsScreen(), width);
      expect(tester.takeException(), isNull);
      expect(find.text('Sin categoría'), findsWidgets);
      expect(find.textContaining('Bachoco'), findsOneWidget);
      await pump(tester, const CategoriesScreen(), width);
      expect(tester.takeException(), isNull);
      expect(find.text('Aceites y grasas'), findsOneWidget);
      expect(find.textContaining('Perecedero'), findsWidgets);
    });

    testWidgets('aviso de despensa sin fondo a $width px', (tester) async {
      await tester.runAsync(() async {
        final trip = pantry.trips.firstWhere((t) => t.id == openTrip);
        final db = await DatabaseService.database;
        await db.update(
          'transactions',
          {'is_paid': 0},
          where: 'id = ?',
          whereArgs: [trip.fundTxId],
        );
        await pantry.load();
      });
      await pump(tester, TripScreen(tripId: openTrip), width);
      expect(tester.takeException(), isNull);
      expect(find.text('Asignar fondo'), findsOneWidget);
      final close = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Cerrar despensa y pagar'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(close.onPressed, isNull);
    });

    testWidgets('por caducar en mi despensa a $width px', (tester) async {
      await pump(tester, const InventoryScreen(), width);
      expect(tester.takeException(), isNull);
      expect(find.text('POR CADUCAR'), findsOneWidget);
    });
  }
}
