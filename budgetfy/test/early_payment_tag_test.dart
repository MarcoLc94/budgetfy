import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/day_detail.dart';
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
  DatabaseService.fileName = 't_early.db';

  Future<FinanceProvider> setup(
    WidgetTester tester, {
    List<String> extra = const [],
  }) async {
    final finance = FinanceProvider();
    await tester.runAsync(() async {
      await DatabaseService.closeForTest();
      await databaseFactory.deleteDatabase(
        join(await getDatabasesPath(), DatabaseService.fileName),
      );
      await finance.add(
        Transaction(
          description: 'Sueldo',
          amount: 8000,
          isIncome: true,
          date: DateTime(2026, 12, 31),
          category: 'Salario',
          isRecurring: true,
          recurringType: RecurringType.fortnight,
        ),
        adjustWeekend: true,
      );
      for (final name in extra) {
        await finance.add(
          Transaction(
            description: name,
            amount: 500,
            isIncome: false,
            date: DateTime(2026, 12, 31),
            category: 'Servicios',
            isRecurring: true,
            recurringType: RecurringType.fortnight,
          ),
          adjustWeekend: true,
        );
      }
      await finance.loadYear(2027);
    });
    return finance;
  }

  Future<void> pumpDay(
    WidgetTester tester,
    FinanceProvider finance,
    DateTime day, {
    double width = 360,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final st = SettingsProvider();
    await st.load();
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: st),
          ChangeNotifierProvider.value(value: finance),
        ],
        child: MaterialApp(theme: AppTheme.dark, home: DayDetail(date: day)),
      ),
    );
    await tester.pump();
  }

  testWidgets('vie 29 ene 2027: etiqueta de pago adelantado', (tester) async {
    final finance = await setup(tester);
    await pumpDay(tester, finance, DateTime(2027, 1, 29));
    expect(
      find.text('Recibes «Sueldo» 2 días antes · su fecha es dom 31 ene'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.runAsync(DatabaseService.closeForTest);
  });

  testWidgets('vie 15 ene 2027 (en su fecha): sin etiqueta', (tester) async {
    final finance = await setup(tester);
    await pumpDay(tester, finance, DateTime(2027, 1, 15));
    expect(find.textContaining('días antes'), findsNothing);
    expect(find.textContaining('Sueldo'), findsWidgets); // sí está el pago
    await tester.runAsync(DatabaseService.closeForTest);
  });

  testWidgets('varios pagos adelantados: fila deslizable a 320 px', (
    tester,
  ) async {
    final finance = await setup(
      tester,
      extra: ['Internet de la casa', 'Gimnasio mensual'],
    );
    await pumpDay(tester, finance, DateTime(2027, 1, 29), width: 320);
    expect(tester.takeException(), isNull);
    final tags = find.textContaining('días antes');
    expect(tags, findsNWidgets(3));
    // En una sola fila (misma altura), no apilados en columna.
    final ys =
        tags
            .evaluate()
            .map((e) => tester.getTopLeft(find.byWidget(e.widget)).dy)
            .toSet();
    expect(ys.length, 1);
    // El último aviso queda fuera de la pantalla y se ve al deslizar.
    double rightmost() => tags
        .evaluate()
        .map((e) => tester.getTopLeft(find.byWidget(e.widget)).dx)
        .reduce((a, b) => a > b ? a : b);
    expect(rightmost(), greaterThan(320));
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(-600, 0),
    );
    await tester.pump();
    expect(rightmost(), lessThan(320));
    await tester.runAsync(DatabaseService.closeForTest);
  });
}
