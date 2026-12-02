import 'package:budgetfy/avatar/avatar_controller.dart';
import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/core/period.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/avatar_edit_screen.dart';
import 'package:budgetfy/screens/avatar_screen.dart';
import 'package:budgetfy/services/database_service.dart';
import 'package:budgetfy/widgets/welcome/welcome.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  DatabaseService.fileName = 't_avatar_screens.db';

  final now = DateTime.now();
  final period = Period(
    DateTime(now.year, now.month, 1),
    DateTime(now.year, now.month + 1, 0),
  );

  Future<(SettingsProvider, FinanceProvider)> setup(
    WidgetTester tester,
    double width,
  ) async {
    final st = SettingsProvider();
    final f = FinanceProvider();
    await tester.runAsync(() async {
      await DatabaseService.closeForTest();
      await databaseFactory.deleteDatabase(
        join(await getDatabasesPath(), DatabaseService.fileName),
      );
      SharedPreferences.setMockInitialValues({'alias': 'Marco'});
      await st.load();
      for (final (d, a, inc, paid, day) in [
        ('Quincena', 8000.0, true, true, 1),
        ('Renta', 5000.0, false, true, 2),
        ('Tarjeta', 1500.0, false, false, 1),
      ]) {
        await DatabaseService.insertTransaction(
          Transaction(
            description: d,
            amount: a,
            isIncome: inc,
            date: DateTime(now.year, now.month, day),
            isPaid: paid,
            category: inc ? 'Salario' : 'Vivienda',
          ),
        );
      }
      await f.loadYear(now.year);
    });
    tester.view.physicalSize = Size(width, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return (st, f);
  }

  Widget app(SettingsProvider st, FinanceProvider f, Widget home) =>
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: st),
          ChangeNotifierProvider.value(value: f),
          // Sin GPU en pruebas: el modelo no carga y se ve la silueta.
          ChangeNotifierProvider(create: (_) => AvatarController()),
        ],
        child: MaterialApp(theme: AppTheme.dark, home: home),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
  }

  for (final width in [320.0, 360.0]) {
    testWidgets('vista del personaje a $width px', (tester) async {
      final (st, f) = await setup(tester, width);
      await tester.pumpWidget(
        app(st, f, AvatarScreen(period: period, title: 'Diciembre')),
      );
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Marco'), findsOneWidget);
      // 8000 − 6500 = 1500 de margen (81 % gastado) → Estable.
      expect(find.text('Estable'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Tienes más ingresos que gastos.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Tienes más ingresos que gastos.'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Editar: abre el editor con las prendas deshabilitadas.
      await tester.tap(find.byTooltip('Editar personaje'));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Gorro'), findsOneWidget);
      expect(find.text('Calzado'), findsOneWidget);
      expect(find.text('Próximamente'), findsNWidgets(4));
      final arrows = tester
          .widgetList<IconButton>(find.byType(IconButton))
          .where(
            (b) =>
                b.icon is Icon &&
                ((b.icon as Icon).icon == Icons.chevron_left_rounded ||
                    (b.icon as Icon).icon == Icons.chevron_right_rounded),
          );
      expect(arrows.length, 8);
      expect(arrows.every((b) => b.onPressed == null), isTrue);
      expect(tester.takeException(), isNull);
      await tester.runAsync(DatabaseService.closeForTest);
    });

    testWidgets('introducción: nombre y personaje a $width px', (tester) async {
      final (st, f) = await setup(tester, width);
      await tester.runAsync(() => st.setAlias(''));
      await tester.pumpWidget(app(st, f, const Welcome()));
      await settle(tester);
      // Ir al último paso.
      for (var i = 0; i < 4; i++) {
        await tester.drag(find.byType(PageView), Offset(-width, 0));
        await tester.pump(const Duration(milliseconds: 600));
      }
      expect(find.text('¿Cómo te llamas?'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final start = find.widgetWithText(ElevatedButton, 'Comenzar');
      expect(tester.widget<ElevatedButton>(start).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'Ana');
      await tester.ensureVisible(find.text('Masculino'));
      await tester.pump();
      await tester.tap(find.text('Masculino'));
      await settle(tester);
      expect(tester.widget<ElevatedButton>(start).onPressed, isNotNull);
      expect(st.avatarGender.name, 'male');
      expect(find.byType(GenderPicker), findsOneWidget);
      await tester.runAsync(DatabaseService.closeForTest);
    });
  }
}
