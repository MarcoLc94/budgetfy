import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/profile.dart';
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

  for (final width in [320.0, 360.0]) {
    testWidgets(
      'perfil: vincular con Google avisa que llega pronto ($width px)',
      (tester) async {
        final st = await settings();
        tester.view.physicalSize = Size(width, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: st,
            child: MaterialApp(
              theme: AppTheme.dark,
              home: const ProfileScreen(),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Cuenta en la nube'), findsOneWidget);
        await tester.tap(find.text('Vincular con Google'));
        await tester.pump();
        expect(find.textContaining('Muy pronto'), findsOneWidget);
        expect(kCloudAvailable, isFalse);
      },
    );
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
