import 'dart:async';

import 'package:budgetfy/avatar/avatar_controller.dart';
import 'package:budgetfy/providers/concept_provider.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/pantry_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/screens/layout.dart';
import 'package:budgetfy/screens/splash.dart';
import 'package:budgetfy/widgets/welcome/welcome.dart';
import 'package:budgetfy/sync/cloud_provider.dart';
import 'package:budgetfy/core/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = SettingsProvider();
  await settings.load();
  final finance = FinanceProvider();
  final concepts = ConceptProvider()..load();
  final pantry = PantryProvider();
  final cloud = CloudProvider();
  // Al llegar cambios de otro teléfono, recargar lo que se ve.
  cloud.onRemoteChanges = () async {
    await concepts.load();
    await finance.reload();
    if (pantry.loaded) await pantry.load();
  };
  // Cambios locales: los triggers los anotan; aquí solo se programa la
  // subida.
  for (final p in [finance, concepts, pantry]) {
    p.addListener(cloud.localChanged);
  }
  unawaited(cloud.load());
  runApp(
    MyApp(
      settings: settings,
      finance: finance,
      concepts: concepts,
      pantry: pantry,
      cloud: cloud,
    ),
  );
}

class MyApp extends StatelessWidget {
  final SettingsProvider settings;
  final FinanceProvider finance;
  final ConceptProvider concepts;
  final PantryProvider pantry;
  final CloudProvider cloud;
  const MyApp({
    super.key,
    required this.settings,
    required this.finance,
    required this.concepts,
    required this.pantry,
    required this.cloud,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: finance),
        ChangeNotifierProvider.value(value: concepts),
        ChangeNotifierProvider.value(value: pantry),
        ChangeNotifierProvider.value(value: cloud),
        // Un solo controlador (y un solo modelo 3D cargado) para toda la app;
        // se libera al cerrar la app junto con el provider.
        ChangeNotifierProvider(create: (_) => AvatarController()),
      ],
      child: Consumer<SettingsProvider>(
        builder:
            (context, s, _) => MaterialApp(
              debugShowCheckedModeBanner: false,
              title: 'Mi presupuesto',
              theme: s.isDark ? AppTheme.dark : AppTheme.light,
              initialRoute: '/',
              routes: {
                '/': (context) => const Splash(),
                '/welcome': (context) => const Welcome(),
                '/dashboard': (context) => const Layout(),
              },
            ),
      ),
    );
  }
}
