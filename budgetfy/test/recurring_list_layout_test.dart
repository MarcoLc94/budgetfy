import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/models/concept.dart';
import 'package:budgetfy/providers/concept_provider.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/recurring_list.dart';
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
  DatabaseService.fileName = 't_reclist.db';

  for (final width in [320.0, 360.0]) {
    testWidgets(
      'tarjetas de recurrentes no se desbordan a ${width.toInt()}px',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final st = SettingsProvider();
        await st.load();
        final finance = FinanceProvider();
        final year = DateTime.now().year;

        await tester.runAsync(() async {
          await DatabaseService.closeForTest();
          await databaseFactory.deleteDatabase(
            join(await getDatabasesPath(), DatabaseService.fileName),
          );
          await finance.add(
            Transaction(
              description: 'Sueldo de la empresa con un nombre largo',
              amount: 125000.50,
              isIncome: true,
              date: DateTime(year, 1, 15),
              category: 'Salario',
              isRecurring: true,
              recurringType: RecurringType.fortnight,
            ),
            until: DateTime(year, 12, 31),
            payOffsetDays: 2,
            adjustWeekend: true,
          );
          await finance.add(
            Transaction(
              description: 'Gimnasio',
              amount: 650,
              isIncome: false,
              date: DateTime(year, 1, 3),
              category: 'Salud',
              isRecurring: true,
              recurringType: RecurringType.custom,
              recurringIntervalDays: 10,
            ),
          );
          await finance.loadYear(year);
        });

        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: st),
              ChangeNotifierProvider.value(value: finance),
              ChangeNotifierProvider.value(
                value: ConceptProvider.withConcepts([
                  for (final n in kDefaultIncomeCategories)
                    Concept(name: n, isIncome: true, isSystem: true),
                ]),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark,
              home: const RecurringList(),
            ),
          ),
        );
        await tester.pump();

        expect(find.textContaining('Sueldo de la empresa'), findsOneWidget);
        expect(find.byIcon(Icons.more_vert), findsNWidgets(2));
        expect(tester.takeException(), isNull);

        // ⋮ → Ver detalles muestra toda la información de la serie.
        await tester.tap(
          find.byIcon(Icons.more_vert).last,
        ); // "Sueldo…" (orden alfabético)
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ver detalles'));
        await tester.pumpAndSettle();
        expect(find.text('Próximo pago'), findsWidgets);
        expect(find.text('2 días antes'), findsOneWidget);
        expect(find.text('Sáb/dom → viernes anterior'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Más abajo: próximos pagos, editar y eliminar.
        final sheetList = find.byType(ListView).last;
        await tester.dragUntilVisible(
          find.text('Editar desde el próximo pago'),
          sheetList,
          const Offset(0, -150),
        );
        await tester.pumpAndSettle();
        expect(find.text('PRÓXIMOS PAGOS'), findsOneWidget);
        expect(find.text('Eliminar serie'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // "Editar desde el próximo pago" abre la hoja de edición.
        await tester.tap(find.text('Editar desde el próximo pago'));
        await tester.pumpAndSettle();
        expect(find.text('Editar Transacción'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.runAsync(DatabaseService.closeForTest);
      },
    );
  }
}
