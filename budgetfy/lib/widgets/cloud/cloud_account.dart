import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:provider/provider.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../providers/settings_provider.dart';
import '../../screens/profile.dart';
import '../../sync/cloud_api.dart';
import '../../sync/cloud_provider.dart';

/// La cuenta en la nube ya se puede vincular (servidor en línea).
const kCloudAvailable = true;

/// ¿El usuario vinculó su cuenta de Google?
bool cloudLinked(BuildContext context) {
  try {
    return Provider.of<CloudProvider>(context, listen: false).linked;
  } on ProviderNotFoundException {
    return false;
  }
}

extension CloudStrings on Strings {
  String _t(String es, String en) => isEn ? en : es;

  String get cloudTitle => _t('Cuenta en la nube', 'Cloud account');
  String get cloudBody => _t(
    'Opcional. Vincula tu cuenta de Google para respaldar tus datos y usarlos en otro teléfono. Sin cuenta, todo sigue funcionando y tus datos se quedan solo en este teléfono.',
    'Optional. Link your Google account to back up your data and use it on another phone. Without an account everything keeps working and your data stays on this phone only.',
  );
  String get cloudLink => _t('Vincular con Google', 'Link with Google');
  String get cloudSoon => _t(
    'Muy pronto: compartir despensas llegará en una próxima actualización.',
    'Coming soon: sharing grocery lists arrives in an upcoming update.',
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
    'Despensas compartidas (muy pronto)',
    'Shared grocery lists (coming soon)',
  );
  String get cloudOffline => _t(
    'Sin conexión. Revisa tu internet e intenta de nuevo.',
    'No connection. Check your internet and try again.',
  );
  String get cloudLinkFailed => _t(
    'No se pudo vincular la cuenta. Intenta de nuevo.',
    'Could not link the account. Try again.',
  );
  String get cloudExpired => _t(
    'Tu sesión venció. Vuelve a vincular tu cuenta para seguir respaldando.',
    'Your session expired. Link your account again to keep backing up.',
  );
  String get cloudChooseTitle =>
      _t('Ya tienes datos en la nube', 'You already have cloud data');
  String get cloudChooseBody => _t(
    'Tu cuenta tiene datos guardados y este teléfono también. ¿Qué quieres hacer?',
    'Your account has saved data and so does this phone. What do you want to do?',
  );
  String get cloudUseCloud => _t(
    'Usar los de la nube (reemplaza los de este teléfono)',
    'Use cloud data (replaces this phone\'s data)',
  );
  String get cloudCombine =>
      _t('Combinar ambos', 'Combine both');
  String get cloudSyncNow => _t('Sincronizar ahora', 'Sync now');
  String get cloudSyncing => _t('Sincronizando…', 'Syncing…');
  String get cloudSyncedJustNow =>
      _t('Respaldado hace un momento', 'Backed up just now');
  String cloudSyncedAgo(int minutes) => minutes < 60
      ? _t('Respaldado hace $minutes min', 'Backed up $minutes min ago')
      : _t(
          'Respaldado hace ${minutes ~/ 60} h',
          'Backed up ${minutes ~/ 60} h ago',
        );
  String get cloudNotSynced => _t('Aún sin respaldar', 'Not backed up yet');
  String get cloudOfflineState => _t(
    'Sin conexión: se respalda al volver la señal',
    'Offline: backs up when you are back online',
  );
  String get cloudErrorState =>
      _t('No se pudo sincronizar', 'Could not sync');
  String cloudPending(int n) =>
      _t('$n cambios por subir', '$n changes to upload');
  String get cloudUsername => _t('Tu @usuario', 'Your @username');
  String get cloudUsernameHint => _t(
    'Así te encontrarán para compartir despensas. 3 a 20 letras, números, punto o guion bajo.',
    'This is how people find you to share lists. 3 to 20 letters, numbers, dot or underscore.',
  );
  String get cloudChooseUsername =>
      _t('Elige tu @usuario', 'Choose your @username');
  String get cloudLogout => _t('Cerrar sesión', 'Sign out');
  String get cloudLogoutBody => _t(
    'Dejarás de respaldar en este teléfono. Tus datos se quedan aquí y en la nube.',
    'This phone stops backing up. Your data stays here and in the cloud.',
  );
  String get cloudDelete =>
      _t('Borrar mi cuenta en la nube', 'Delete my cloud account');
  String get cloudDeleteBody => _t(
    'Se borrará tu cuenta y todo lo guardado en la nube, sin forma de recuperarlo. Este teléfono conserva sus datos.',
    'Your account and everything saved in the cloud will be deleted permanently. This phone keeps its data.',
  );
  String get cloudDeleteConfirm => _t('Borrar', 'Delete');
  String get cloudDeleted =>
      _t('Cuenta en la nube borrada', 'Cloud account deleted');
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
          onPressed: () => navigator.push(
            MaterialPageRoute(builder: (_) => const ProfileScreen()),
          ),
        ),
      ),
    );
}

/// Tarjeta del perfil: vincular la cuenta o ver su estado.
class CloudAccountCard extends StatefulWidget {
  const CloudAccountCard({super.key});

  @override
  State<CloudAccountCard> createState() => _CloudAccountCardState();
}

class _CloudAccountCardState extends State<CloudAccountCard> {
  bool _busy = false;

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _link(CloudProvider cloud) async {
    final s = context.read<SettingsProvider>().strings;
    setState(() => _busy = true);
    try {
      final ok = await cloud.link(choose: () => _chooseMerge(s));
      if (ok && mounted && cloud.user?.username.isEmpty == true) {
        await _editUsername(cloud);
      }
    } on GoogleSignInException catch (e) {
      if (e.code != GoogleSignInExceptionCode.canceled) {
        debugPrint('Google Sign-In: $e');
        _toast(s.cloudLinkFailed);
      }
    } on CloudException catch (e) {
      _toast(e.offline ? s.cloudOffline : s.cloudLinkFailed);
    } catch (e) {
      debugPrint('vincular: $e');
      _toast(s.cloudLinkFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<LinkChoice?> _chooseMerge(Strings s) => showDialog<LinkChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surfaceBg,
      title: Text(s.cloudChooseTitle),
      content: Text(s.cloudChooseBody),
      actionsAlignment: MainAxisAlignment.center,
      actionsOverflowDirection: VerticalDirection.down,
      actions: [
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.pop(ctx, LinkChoice.useCloud),
            child: Text(s.cloudUseCloud, textAlign: TextAlign.center),
          ),
        ),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: () => Navigator.pop(ctx, LinkChoice.combine),
            child: Text(s.cloudCombine),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(s.cancel),
        ),
      ],
    ),
  );

  Future<void> _editUsername(CloudProvider cloud) async {
    final s = context.read<SettingsProvider>().strings;
    final ctrl = TextEditingController(text: cloud.user?.username ?? '');
    String? error;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          Future<void> save() async {
            final msg = await cloud.setUsername(ctrl.text);
            if (msg == null) {
              if (ctx.mounted) Navigator.pop(ctx);
            } else {
              setDialog(() => error = msg);
            }
          }

          return AlertDialog(
            backgroundColor: AppColors.surfaceBg,
            title: Text(s.cloudChooseUsername),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  maxLength: 21,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => save(),
                  decoration: InputDecoration(
                    prefixText: '@',
                    errorText: error,
                  ),
                ),
                Text(
                  s.cloudUsernameHint,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(s.cancel),
              ),
              FilledButton(onPressed: save, child: Text(s.save)),
            ],
          );
        },
      ),
    );
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceBg,
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(context.read<SettingsProvider>().strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _logout(CloudProvider cloud) async {
    final s = context.read<SettingsProvider>().strings;
    if (!await _confirm(s.cloudLogout, s.cloudLogoutBody, s.cloudLogout)) {
      return;
    }
    setState(() => _busy = true);
    await cloud.logout();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _delete(CloudProvider cloud) async {
    final s = context.read<SettingsProvider>().strings;
    if (!await _confirm(s.cloudDelete, s.cloudDeleteBody, s.cloudDeleteConfirm)) {
      return;
    }
    setState(() => _busy = true);
    try {
      await cloud.deleteAccount();
      _toast(s.cloudDeleted);
    } on CloudException catch (e) {
      _toast(e.offline ? s.cloudOffline : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _status(Strings s, CloudProvider c) {
    switch (c.state) {
      case SyncState.syncing:
        return s.cloudSyncing;
      case SyncState.offline:
        return s.cloudOfflineState;
      case SyncState.error:
        return s.cloudErrorState;
      case SyncState.idle:
        final last = c.lastSync;
        if (last == null) return s.cloudNotSynced;
        final m = DateTime.now().difference(last).inMinutes;
        return m < 1 ? s.cloudSyncedJustNow : s.cloudSyncedAgo(m);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final cloud = context.watch<CloudProvider?>();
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

    final header = Row(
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
        if (_busy || cloud?.state == SyncState.syncing)
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
      ],
    );

    final user = cloud?.user;
    final List<Widget> body;
    if (cloud == null || user == null) {
      body = [
        const SizedBox(height: 8),
        if (cloud?.expired == true) ...[
          Text(
            s.cloudExpired,
            style: TextStyle(color: AppColors.accent, fontSize: 13),
          ),
          const SizedBox(height: 6),
        ],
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
            onPressed: cloud == null || _busy ? null : () => _link(cloud),
            icon: const Icon(Icons.account_circle_outlined),
            label: Text(s.cloudLink),
          ),
        ),
      ];
    } else {
      final name = user.name.isNotEmpty ? user.name : user.email;
      body = [
        const SizedBox(height: 10),
        Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: AppColors.lightPurple.withValues(alpha: 0.25),
              child: Text(
                name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    user.email,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _busy ? null : () => _editUsername(cloud),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Icon(
                  Icons.alternate_email,
                  size: 18,
                  color: AppColors.lightPurple,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    user.username.isEmpty
                        ? s.cloudChooseUsername
                        : '@${user.username}',
                    style: TextStyle(
                      color: user.username.isEmpty
                          ? AppColors.lightPurple
                          : AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  Icons.edit_outlined,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(
                cloud.state == SyncState.offline ||
                        cloud.state == SyncState.error
                    ? Icons.cloud_off_outlined
                    : Icons.cloud_done_outlined,
                size: 18,
                color: AppColors.lightPurple,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  [
                    _status(s, cloud),
                    if (cloud.pending > 0) s.cloudPending(cloud.pending),
                  ].join(' · '),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 46,
          child: OutlinedButton.icon(
            onPressed: _busy || cloud.state == SyncState.syncing
                ? null
                : cloud.syncNow,
            icon: const Icon(Icons.sync),
            label: Text(s.cloudSyncNow),
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: _busy ? null : () => _logout(cloud),
              child: Text(s.cloudLogout),
            ),
            TextButton(
              onPressed: _busy ? null : () => _delete(cloud),
              style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
              child: Text(s.cloudDelete),
            ),
          ],
        ),
      ];
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, ...body],
      ),
    );
  }
}
