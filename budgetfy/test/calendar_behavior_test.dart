import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SettingsProvider> pumpCustom(
  WidgetTester tester,
  DateTime start,
  DateTime end, {
  bool calendar = true,
}) async {
  SharedPreferences.setMockInitialValues({
    'dash_period': 'custom',
    'dash_calendar': calendar,
    'period_start': start.toIso8601String(),
    'period_end': end.toIso8601String(),
  });
  final st = SettingsProvider();
  await st.load();
  tester.view.physicalSize = const Size(393, 3000); // alto para ver todo
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: st),
        ChangeNotifierProvider(create: (_) => FinanceProvider()),
      ],
      child: MaterialApp(theme: AppTheme.dark, home: const Dashboard()),
    ),
  );
  await tester.pump();
  return st;
}

void main() {
  testWidgets('personalizado 15 nov–14 dic: meses reales, sin "31 de nov"', (
    tester,
  ) async {
    await pumpCustom(tester, DateTime(2026, 11, 15), DateTime(2026, 12, 14));
    expect(find.text('Noviembre 2026'), findsOneWidget);
    expect(find.text('Diciembre 2026'), findsOneWidget);
    expect(find.text('Octubre 2026'), findsNothing);
    // Solo diciembre tiene día 31; noviembre termina en 30.
    expect(find.text('31'), findsOneWidget);
    expect(find.text('30'), findsNWidgets(2));
  });

  testWidgets('febrero bisiesto muestra 29 días', (tester) async {
    await pumpCustom(tester, DateTime(2028, 2, 1), DateTime(2028, 2, 29));
    expect(find.text('Febrero 2028'), findsOneWidget);
    expect(find.text('29'), findsOneWidget);
    expect(find.text('30'), findsNothing);
  });

  testWidgets('el personalizado no se mueve al deslizar a los lados', (
    tester,
  ) async {
    await pumpCustom(tester, DateTime(2026, 11, 15), DateTime(2026, 12, 14));
    final label = find.textContaining('15 nov – 14 dic');
    expect(label, findsWidgets);
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(-300, 0),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('15 nov – 14 dic'), findsWidgets);
    expect(find.textContaining('15 dic'), findsNothing);
  });

  testWidgets('el toggle cambia con un toque en cualquier parte', (
    tester,
  ) async {
    final st = await pumpCustom(
      tester,
      DateTime(2026, 11, 15),
      DateTime(2026, 12, 14),
    );
    expect(st.dashCalendar, isTrue);
    // Tocar el ícono del segmento ya activo también alterna.
    await tester.tap(find.byIcon(Icons.calendar_month_outlined));
    await tester.pump();
    expect(st.dashCalendar, isFalse);
    await tester.tap(find.byIcon(Icons.view_agenda_outlined));
    await tester.pump();
    expect(st.dashCalendar, isTrue);
  });

  test('calendario es la vista predeterminada', () async {
    SharedPreferences.setMockInitialValues({});
    final st = SettingsProvider();
    await st.load();
    expect(st.dashCalendar, isTrue);
  });

  testWidgets('tocar Ingresos/Gastos en la card muestra su lista y regresa', (
    tester,
  ) async {
    await pumpCustom(tester, DateTime(2026, 11, 15), DateTime(2026, 12, 14));
    expect(find.text('Noviembre 2026'), findsOneWidget);

    await tester.tap(find.text('Ingresos'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Noviembre 2026'), findsNothing); // ya no el calendario
    expect(find.textContaining('Ingresos · 0 movimientos'), findsOneWidget);

    await tester.tap(find.text('Gastos'));
    await tester.pump();
    expect(find.textContaining('Gastos · 0 movimientos'), findsOneWidget);

    await tester.tap(find.text('Gastos')); // otra vez: regresa
    await tester.pump();
    expect(find.text('Noviembre 2026'), findsOneWidget);
  });
}
