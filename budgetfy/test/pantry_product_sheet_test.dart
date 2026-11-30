import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/providers/pantry_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/pantry/product_sheet.dart';
import 'package:budgetfy/services/database_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  DatabaseService.fileName = 't_pantry_sheet.db';

  testWidgets('al crear un producto se eligen categoría y marca', (
    tester,
  ) async {
    final pantry = PantryProvider();
    final st = SettingsProvider();
    await tester.runAsync(() async {
      await DatabaseService.closeForTest();
      await databaseFactory.deleteDatabase(
        join(await getDatabasesPath(), DatabaseService.fileName),
      );
      SharedPreferences.setMockInitialValues({});
      await st.load();
      await pantry.load();
    });
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: st),
          ChangeNotifierProvider.value(value: pantry),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () => showProductSheet(context, initialName: 'Leche'),
                    child: const Text('abrir'),
                  ),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo producto'), findsOneWidget);

    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
    }

    // Categoría existente, elegida del autocompletado.
    await tester.enterText(
      find.widgetWithText(TextField, 'Buscar o crear categoría'),
      'lact',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lácteos').last);
    await settle();
    // Marca nueva: se crea al dar enter.
    await tester.enterText(
      find.widgetWithText(TextField, 'Buscar o crear marca'),
      'Lala',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle();
    expect(find.text('Lácteos'), findsOneWidget);
    expect(find.text('Lala'), findsOneWidget);

    await tester.tap(find.text('Guardar'));
    await settle();

    final leche = pantry.products.single;
    expect(leche.name, 'Leche');
    expect(pantry.category(leche.categoryId)?.name, 'Lácteos');
    expect(pantry.brand(leche.brandId)?.name, 'Lala');
    await tester.runAsync(DatabaseService.closeForTest);
  });
}
