import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/core/period.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/period_detail.dart';
import 'package:budgetfy/services/database_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  DatabaseService.fileName = 't_period_real.db';

  final start = DateTime(2026, 12, 1);
  final end = DateTime(2026, 12, 15);

  Future<void> seed() async {
    await DatabaseService.closeForTest();
    await databaseFactory.deleteDatabase(
      join(await getDatabasesPath(), DatabaseService.fileName),
    );
    Future<void> tx(String d, double a, bool income, bool paid, DateTime day) =>
        DatabaseService.insertTransaction(
          Transaction(
            description: d,
            amount: a,
            isIncome: income,
            date: day,
            isPaid: paid,
          ),
        );
    // Antes del periodo: 1000 recibidos y 300 pendientes de pagar.
    await tx('Saldo', 1000, true, true, DateTime(2026, 11, 20));
    await tx('Pendiente viejo', 300, false, false, DateTime(2026, 11, 25));
    // En el periodo.
    await tx('Quincena', 8000, true, true, DateTime(2026, 12, 1));
    await tx('Renta', 5000, false, true, DateTime(2026, 12, 2));
    await tx('Tarjeta', 2000, false, false, DateTime(2026, 12, 10));
    await tx('Freelance', 1500, true, false, DateTime(2026, 12, 12));
  }

  for (final width in [320.0, 360.0]) {
    testWidgets('balance esperado vs real a $width px', (tester) async {
      final st = SettingsProvider();
      await tester.runAsync(() async {
        await seed();
        SharedPreferences.setMockInitialValues({});
        await st.load();
      });
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<void> settle() async {
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
      }

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: st),
            ChangeNotifierProvider(create: (_) => FinanceProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: PeriodDetail(initial: Period(start, end)),
          ),
        ),
      );
      await settle();
      expect(tester.takeException(), isNull);

      // Esperado: 8000 + 1500 − 5000 − 2000.
      expect(find.text('+\$2,500.00'), findsOneWidget);
      expect(find.text('Real hasta ahora: \$3,000.00'), findsOneWidget);

      await tester.tap(find.text('Real'));
      await settle();
      expect(tester.takeException(), isNull);
      // Real: solo la quincena recibida y la renta pagada.
      expect(find.text('+\$3,000.00'), findsOneWidget);
      expect(find.text('Esperado al final: \$2,500.00'), findsOneWidget);
      expect(st.periodReal, isTrue);

      // Con lo que traigo de antes: esperado 700, real 1000.
      await tester.tap(find.byType(Switch));
      await settle();
      expect(find.text('+\$4,000.00'), findsOneWidget);
      expect(find.text('Esperado al final: \$3,200.00'), findsOneWidget);

      // Marcar la tarjeta como pagada la vuelve real.
      // (Como al tocar su chip: pasa por FinanceProvider y la pantalla
      // se recalcula sola.)
      final finance = Provider.of<FinanceProvider>(
        tester.element(find.byType(PeriodDetail)),
        listen: false,
      );
      await tester.runAsync(() async {
        final txs = await DatabaseService.getByRange(start, end);
        await finance.setPaid(
          txs.firstWhere((t) => t.description == 'Tarjeta'),
          true,
        );
      });
      await settle();
      expect(find.text('+\$2,000.00'), findsOneWidget);
      await tester.runAsync(DatabaseService.closeForTest);
    });
  }
}
