import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../core/pantry_strings.dart';
import '../../providers/settings_provider.dart';
import '../../screens/concepts.dart';
import '../../screens/pantry/pantry_home.dart';
import '../../screens/period_detail.dart';
import '../../screens/profile.dart';
import '../../screens/recurring_list.dart';
import '../../screens/settings.dart';

/// Panel lateral derecho con el usuario y los módulos de la app. Se abre al
/// tocar el avatar; el fondo queda desenfocado y se cierra tocando fuera o
/// deslizando hacia la derecha.
Future<void> showModulesPanel(BuildContext context) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'menu',
    barrierColor: Colors.black26,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => const _ModulesPanel(),
    transitionBuilder: (context, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return Stack(
        children: [
          // Desenfoque del fondo, animado junto con la entrada del panel.
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: curved,
                builder:
                    (_, _) => BackdropFilter(
                      filter: ui.ImageFilter.blur(
                        sigmaX: 6 * curved.value,
                        sigmaY: 6 * curved.value,
                      ),
                      child: const SizedBox.expand(),
                    ),
              ),
            ),
          ),
          SlideTransition(
            position: Tween(
              begin: const Offset(1, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        ],
      );
    },
  );
}

class _ModulesPanel extends StatelessWidget {
  const _ModulesPanel();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final s = settings.strings;
    final width = (MediaQuery.of(context).size.width * 0.8).clamp(0.0, 320.0);
    final navigator = Navigator.of(context);

    void open(Widget screen) {
      navigator.pop(); // cierra el panel
      navigator.push(MaterialPageRoute(builder: (_) => screen));
    }

    final modules = <(IconData, String, Widget?)>[
      (Icons.account_balance_wallet_outlined, s.menuBudget, null),
      (Icons.shopping_basket_outlined, s.pantry, const PantryHome()),
      (Icons.date_range_rounded, s.customPeriod, const PeriodDetail()),
      (Icons.repeat_rounded, s.recurring, const RecurringList()),
      (Icons.label_outline_rounded, s.concepts, const ConceptsScreen()),
      (Icons.settings_outlined, s.settings, const SettingsScreen()),
    ];

    return Align(
      alignment: Alignment.centerRight,
      child: GestureDetector(
        // Deslizar hacia la derecha cierra el panel.
        onHorizontalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) > 200) navigator.pop();
        },
        child: Material(
          color: AppColors.surfaceBg,
          elevation: 12,
          borderRadius: const BorderRadius.horizontal(
            left: Radius.circular(24),
          ),
          child: SizedBox(
            width: width,
            height: double.infinity,
            child: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                children: [
                  _UserHeader(
                    initial: settings.aliasInitial,
                    name:
                        settings.alias.isEmpty ? s.addYourName : settings.alias,
                    hasName: settings.alias.isNotEmpty,
                    configureLabel: s.configureProfile,
                    onConfigure: () => open(const ProfileScreen()),
                  ),
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.only(left: 8, bottom: 6),
                    child: Text(
                      s.modules.toUpperCase(),
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  for (final (icon, label, screen) in modules)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Material(
                        color:
                            screen == null
                                ? AppColors.primaryPurple.withValues(
                                  alpha: 0.15,
                                )
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          leading: Icon(
                            icon,
                            color:
                                screen == null
                                    ? AppColors.lightPurple
                                    : AppColors.textSecondary,
                          ),
                          title: Text(
                            label,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight:
                                  screen == null
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                            ),
                          ),
                          // "Presupuesto" es la pantalla actual: solo cierra.
                          onTap:
                              () =>
                                  screen == null
                                      ? navigator.pop()
                                      : open(screen),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UserHeader extends StatelessWidget {
  final String initial;
  final String name;
  final bool hasName;
  final String configureLabel;
  final VoidCallback onConfigure;

  const _UserHeader({
    required this.initial,
    required this.name,
    required this.hasName,
    required this.configureLabel,
    required this.onConfigure,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [AppColors.primaryPurple, AppColors.lightPurple],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            initial,
            style: TextStyle(
              color: AppColors.onPrimary,
              fontSize: 30,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          name,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: hasName ? AppColors.textPrimary : AppColors.textSecondary,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: onConfigure,
          icon: const Icon(Icons.manage_accounts_outlined, size: 18),
          label: Text(configureLabel),
        ),
      ],
    );
  }
}
