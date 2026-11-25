import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/models/concept.dart';
import 'package:budgetfy/providers/concept_provider.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/widgets/common/add_transaction_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('hoja de nuevo movimiento: opciones de quincena caben en 360px', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final st = SettingsProvider();
    await st.load();
    final finance = FinanceProvider();
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: st),
          ChangeNotifierProvider.value(value: finance),
          ChangeNotifierProvider.value(
            value: ConceptProvider.withConcepts([
              for (final n in kDefaultExpenseCategories)
                Concept(name: n, isIncome: false, isSystem: true),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(body: AddTransactionSheet(provider: finance)),
        ),
      ),
    );
    await tester.tap(find.text('Recurrente'));
    await tester.pumpAndSettle();
    for (final f in ['Quincenal', 'Catorcenal', 'Mensual']) {
      await tester.tap(find.text(f));
      await tester.pumpAndSettle();
      expect(find.text('Pago anticipado'), findsOneWidget);
      expect(find.text('Permitir pago en fin de semana'), findsOneWidget);
    }
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pump();
    expect(find.text('1 día antes'), findsOneWidget);
    await tester.tap(find.text('Diario'));
    await tester.pumpAndSettle();
    expect(find.text('Pago anticipado'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
