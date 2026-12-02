import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../providers/settings_provider.dart';
import '../../screens/profile.dart';

/// ¿Ya se puede vincular una cuenta? El servidor aún no está en línea: la
/// app funciona completa sin cuenta (datos locales) y estas funciones se
/// activan en una próxima versión.
const kCloudAvailable = false;

/// ¿El usuario vinculó su cuenta de Google? (aún no es posible).
bool cloudLinked(BuildContext context) => false;

extension CloudStrings on Strings {
  String _t(String es, String en) => isEn ? en : es;

  String get cloudTitle => _t('Cuenta en la nube', 'Cloud account');
  String get cloudBody => _t(
    'Opcional. Vincula tu cuenta de Google para respaldar tus datos, usarlos en otro teléfono y compartir despensas con otras personas. Sin cuenta, todo sigue funcionando y tus datos se quedan solo en este teléfono.',
    'Optional. Link your Google account to back up your data, use it on another phone and share grocery lists with others. Without an account everything keeps working and your data stays on this phone only.',
  );
  String get cloudLink => _t('Vincular con Google', 'Link with Google');
  String get cloudSoon => _t(
    'Muy pronto: la vinculación con Google llegará en una próxima actualización.',
    'Coming soon: linking with Google arrives in an upcoming update.',
  );
  String get cloudRequired => _t(
    'Vincula tu cuenta de Google para usar esta función.',
    'Link your Google account to use this feature.',
  );
  String get cloudRequiredShare => _t(
    'Vincula tu cuenta de Google para compartir esta despensa.',
    'Link your Google account to share this list.',
  );
  String get cloudLinkAction => _t('Vincular', 'Link');
  String get cloudShareTooltip =>
      _t('Compartir con colaboradores', 'Share with collaborators');
  String get cloudBenefitBackup =>
      _t('Respaldo automático', 'Automatic backup');
  String get cloudBenefitDevices =>
      _t('Tus datos en otro teléfono', 'Your data on another phone');
  String get cloudBenefitShare => _t(
    'Despensas compartidas con colaboradores',
    'Grocery lists shared with collaborators',
  );
}

/// Muestra el aviso de que la función requiere cuenta, con acceso directo
/// a vincularla.
void requireCloudAccount(BuildContext context, {String? message}) {
  final s = context.read<SettingsProvider>().strings;
  final navigator = Navigator.of(context);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message ?? s.cloudRequired),
        action: SnackBarAction(
          label: s.cloudLinkAction,
          onPressed:
              () => navigator.push(
                MaterialPageRoute(builder: (_) => const ProfileScreen()),
              ),
        ),
      ),
    );
}

/// Tarjeta del perfil: qué da vincular la cuenta y el botón para hacerlo.
class CloudAccountCard extends StatelessWidget {
  const CloudAccountCard({super.key});

  void _link(BuildContext context) {
    final s = context.read<SettingsProvider>().strings;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(s.cloudSoon)));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    Widget benefit(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.lightPurple),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13.5),
            ),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_outlined, color: AppColors.lightPurple),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.cloudTitle,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            s.cloudBody,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              height: 1.35,
            ),
          ),
          benefit(Icons.backup_outlined, s.cloudBenefitBackup),
          benefit(Icons.devices_outlined, s.cloudBenefitDevices),
          benefit(Icons.group_add_outlined, s.cloudBenefitShare),
          const SizedBox(height: 14),
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              onPressed: () => _link(context),
              icon: const Icon(Icons.account_circle_outlined),
              label: Text(s.cloudLink),
            ),
          ),
        ],
      ),
    );
  }
}
