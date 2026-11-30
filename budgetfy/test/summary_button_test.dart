import 'package:budgetfy/core/app_strings.dart';
import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/core/period.dart';
import 'package:budgetfy/core/period_format.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/dashboard.dart';
import 'package:budgetfy/services/database_service.dart';
import 'package:budgetfy/widgets/avatar/avatar_bust.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  DatabaseService.fileName = 't_summary.db';

  testWidgets('Resumen abre el resumen del periodo visible (semanal)', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'dash_period': 'weekly',
      'dash_calendar': true,
    });
    final st = SettingsProvider();
    await st.load();
    tester.view.physicalSize = const Size(360, 800);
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

    expect(find.byType(AvatarBust), findsOneWidget);
    expect(tester.takeException(), isNull);

    final week = const PeriodConfig(
      PeriodType.weekly,
    ).containing(DateTime.now());
    final label = periodRangeLabel(Strings.es, week, PeriodType.weekly);

    await tester.tap(find.text('Resumen'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // transición
    expect(find.text('Resumen · $label'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // El personalizado guardado no se modifica por abrir el resumen.
    expect(st.customRange, isNull);
    await tester.runAsync(DatabaseService.closeForTest);
  });
}
