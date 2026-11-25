import 'package:budgetfy/core/app_strings.dart';
import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/core/period.dart';
import 'package:budgetfy/core/period_format.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const s = Strings.es;

Future<void> pumpDash(WidgetTester tester, String type, bool calendar) async {
  SharedPreferences.setMockInitialValues({
    'dash_period': type,
    'dash_calendar': calendar,
  });
  final st = SettingsProvider();
  await st.load();
  tester.view.physicalSize = const Size(393, 851);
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
}

Future<void> swipe(WidgetTester tester, double dx) async {
  await tester.fling(find.byType(PageView).last, Offset(dx, 0), 1000);
  await tester.pumpAndSettle();
}

String monthTitle(DateTime d) => '${s.monthsFull[d.month - 1]} ${d.year}';

void main() {
  final now = DateTime.now();
  final thisMonth = DateTime(now.year, now.month, 1);
  final nextMonth = DateTime(now.year, now.month + 1, 1);
  final prevMonth = DateTime(now.year, now.month - 1, 1);

  testWidgets('cerrar la lista no desfasa el calendario (no salta un mes)', (
    tester,
  ) async {
    await pumpDash(tester, 'monthly', true);
    await swipe(tester, -300); // mes siguiente
    expect(find.text(monthTitle(nextMonth)), findsWidgets);

    await tester.tap(find.text('Ingresos'));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    // Al volver sigue en el mismo mes…
    expect(find.text(monthTitle(nextMonth)), findsWidgets);
    // …y un mes atrás es el actual, no dos meses atrás.
    await swipe(tester, 300);
    expect(find.text(monthTitle(thisMonth)), findsWidgets);
    expect(find.text(monthTitle(prevMonth)), findsNothing);
  });

  testWidgets('en la lista de ingresos se desliza al siguiente periodo', (
    tester,
  ) async {
    await pumpDash(tester, 'weekly', true);
    const cfg = PeriodConfig(PeriodType.weekly);
    final current = cfg.containing(now);
    final next = cfg.shift(current, 1);

    await tester.tap(find.text('Ingresos'));
    await tester.pump();
    expect(find.textContaining('Ingresos · '), findsWidgets);

    await swipe(tester, -300);
    expect(find.textContaining('Ingresos · '), findsWidgets); // sigue la lista
    expect(
      find.textContaining(periodRangeLabel(s, next, PeriodType.weekly)),
      findsWidgets,
    );
  });

  testWidgets('vista de 12 meses: deslizar la lista mueve la card', (
    tester,
  ) async {
    await pumpDash(tester, 'monthly', false);
    await tester.tap(find.text('Ingresos').first);
    await tester.pump();
    await swipe(tester, -300);
    expect(
      find.textContaining(
        '${s.balance} — ${s.monthsFull[nextMonth.month - 1]}',
      ),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
  });
}
