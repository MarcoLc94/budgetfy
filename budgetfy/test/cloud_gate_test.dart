import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/profile.dart';
import 'package:budgetfy/sync/cloud_api.dart';
import 'package:budgetfy/sync/cloud_provider.dart';
import 'package:budgetfy/widgets/cloud/cloud_account.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<SettingsProvider> settings() async {
    SharedPreferences.setMockInitialValues({});
    final st = SettingsProvider();
    await st.load();
    return st;
  }

  const user = CloudUser(
    id: 'u',
    email: 'una.persona.con.correo.largo@example.com',
    name: 'Nombre Bastante Largo de Prueba',
    username: '',
    personalSpaceId: 's',
  );

  Future<void> pumpProfile(
    WidgetTester tester,
    double width,
    CloudProvider cloud,
  ) async {
    final st = await settings();
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: st),
          ChangeNotifierProvider.value(value: cloud),
        ],
        child: MaterialApp(theme: AppTheme.dark, home: const ProfileScreen()),
      ),
    );
  }

  for (final width in [320.0, 360.0]) {
    testWidgets('perfil sin cuenta: invita a vincular ($width px)', (
      tester,
    ) async {
      await pumpProfile(tester, width, CloudProvider());
      expect(tester.takeException(), isNull);
      expect(find.text('Cuenta en la nube'), findsOneWidget);
      expect(find.text('Vincular con Google'), findsOneWidget);
      expect(kCloudAvailable, isTrue);
    });

    testWidgets('perfil con cuenta: estado, @usuario y acciones ($width px)', (
      tester,
    ) async {
      final cloud = CloudProvider()
        ..debugShowLinked(
          user,
          lastSync: DateTime.now().subtract(const Duration(minutes: 5)),
          pending: 3,
        );
      await pumpProfile(tester, width, cloud);
      expect(tester.takeException(), isNull);
      expect(find.text('Elige tu @usuario'), findsOneWidget);
      expect(find.textContaining('Respaldado hace 5 min'), findsOneWidget);
      expect(find.textContaining('3 cambios por subir'), findsOneWidget);
      expect(find.text('Sincronizar ahora'), findsOneWidget);
      expect(find.text('Cerrar sesión'), findsOneWidget);
      expect(find.text('Borrar mi cuenta en la nube'), findsOneWidget);
      expect(find.text('Vincular con Google'), findsNothing);
    });
  }

  testWidgets('función que requiere cuenta: aviso con acceso a vincular', (
    tester,
  ) async {
    final st = await settings();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: st,
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed: () => requireCloudAccount(context),
                    child: const Text('compartir'),
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('compartir'));
    await tester.pump();
    expect(
      find.text('Vincula tu cuenta de Google para usar esta función.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Vincular'));
    await tester.pumpAndSettle();
    expect(find.text('Cuenta en la nube'), findsOneWidget);
  });
}
