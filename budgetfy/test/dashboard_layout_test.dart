import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/core/period.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dibuja el dashboard en cada combinación periodo × vista a tamaño de
/// teléfono chico y falla si hay overflow o cualquier excepción de layout.
void main() {
  for (final type in PeriodType.values) {
    for (final calendar in [false, true]) {
      testWidgets(
        'dashboard ${type.name} ${calendar ? 'calendario' : 'lista'}',
        (tester) async {
          final now = DateTime.now();
          SharedPreferences.setMockInitialValues({
            'dash_period': type.name,
            'dash_calendar': calendar,
            'biweekly_anchor':
                DateTime(now.year, now.month, 1).toIso8601String(),
            'period_start': DateTime(now.year, now.month, 1).toIso8601String(),
            'period_end': DateTime(now.year, now.month, 20).toIso8601String(),
          });
          final settings = SettingsProvider();
          await settings.load();

          tester.view.physicalSize = const Size(360, 740);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider.value(value: settings),
                ChangeNotifierProvider(create: (_) => FinanceProvider()),
              ],
              child: MaterialApp(theme: AppTheme.dark, home: const Dashboard()),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);

          // Deslizar al siguiente periodo (o mes) tampoco debe romper nada.
          if (type == PeriodType.custom) {
            // Rango fijo: se recorre hacia abajo, toda la pantalla.
            await tester.drag(
              find.byType(CustomScrollView),
              const Offset(0, -600),
            );
            await tester.pump();
            expect(tester.takeException(), isNull);
          } else if (!(type == PeriodType.monthly && !calendar)) {
            await tester.fling(
              find.byType(PageView).last,
              const Offset(-300, 0),
              1000,
            );
            await tester.pump(const Duration(milliseconds: 600));
            expect(tester.takeException(), isNull);
          }
        },
      );
    }
  }
}
