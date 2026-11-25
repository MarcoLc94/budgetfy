import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/models/concept.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/providers/concept_provider.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/dashboard.dart';
import 'package:budgetfy/widgets/common/add_transaction_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

ConceptProvider sampleConcepts() => ConceptProvider.withConcepts([
  for (final n in kDefaultIncomeCategories)
    Concept(name: n, isIncome: true, isSystem: true),
  for (final n in kDefaultExpenseCategories)
    Concept(name: n, isIncome: false, isSystem: true),
  const Concept(name: 'Viejo', isIncome: false, hidden: true),
]);

Future<void> pump(WidgetTester tester, Widget home) async {
  SharedPreferences.setMockInitialValues({});
  final st = SettingsProvider();
  await st.load();
  tester.view.physicalSize = const Size(360, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: st),
        ChangeNotifierProvider(create: (_) => FinanceProvider()),
        ChangeNotifierProvider.value(value: sampleConcepts()),
      ],
      child: MaterialApp(theme: AppTheme.dark, home: home),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('hoja: buscar filtra (sin acentos) y ofrece crear', (
    tester,
  ) async {
    await pump(
      tester,
      Builder(
        builder:
            (context) => Scaffold(
              body: AddTransactionSheet(
                provider: context.read<FinanceProvider>(),
              ),
            ),
      ),
    );
    // Gasto por defecto: se ven conceptos de gasto, no los ocultos.
    expect(find.text('Comida'), findsOneWidget);
    expect(find.text('Viejo'), findsNothing);

    await tester.tap(find.text('Ingreso'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, 'pension');
    await tester.pump();
    expect(find.text('Pensión'), findsOneWidget);
    expect(find.text('Salario'), findsNothing);
    expect(
      find.textContaining('Crear'),
      findsOneWidget,
    ); // "pension" ≠ "Pensión" exacto

    await tester.enterText(find.byType(TextField).last, 'Aguinaldo');
    await tester.pump();
    expect(find.text('Crear “Aguinaldo”'), findsOneWidget);
    await tester.tap(find.text('Crear “Aguinaldo”'));
    await tester.pumpAndSettle();
    // Se abre la ventana con el nombre ya escrito y el tipo del movimiento.
    expect(find.text('Nuevo concepto'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Aguinaldo'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('el avatar abre el panel de módulos', (tester) async {
    await pump(tester, const Dashboard());
    await tester.tap(find.text('?')); // avatar sin alias
    await tester.pumpAndSettle();
    for (final m in [
      'Presupuesto',
      'Periodo personalizado',
      'Recurrentes',
      'Conceptos',
      'Configuración',
      'Configurar perfil',
      'Agrega tu nombre',
    ]) {
      expect(find.text(m), findsOneWidget, reason: m);
    }
    await tester.tap(find.text('Conceptos'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo concepto'), findsOneWidget); // botón de la pantalla
    expect(find.text('Pensión'), findsNothing); // pestaña de gastos
    await tester.tap(find.text('Ingresos'));
    await tester.pump();
    expect(find.text('Pensión'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editar un movimiento único muestra la opción Recurrente', (
    tester,
  ) async {
    final t = Transaction(
      id: 1,
      description: 'Renta',
      amount: 4000,
      isIncome: false,
      date: DateTime(2026, 11, 5),
      category: 'Vivienda',
    );
    await pump(
      tester,
      Builder(
        builder:
            (context) => Scaffold(
              body: AddTransactionSheet(
                provider: context.read<FinanceProvider>(),
                initialTransaction: t,
              ),
            ),
      ),
    );
    expect(find.text('Editar Transacción'), findsOneWidget);
    expect(find.text('Recurrente'), findsOneWidget);
    await tester.tap(find.text('Recurrente'));
    await tester.pumpAndSettle();
    expect(find.text('Quincenal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
