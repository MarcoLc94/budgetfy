import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../core/app_strings.dart';
import '../core/app_theme.dart';
import '../providers/concept_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/pantry_provider.dart';
import '../providers/settings_provider.dart';
import '../services/database_service.dart';
import '../avatar/avatar_gender.dart';
import '../debug/avatar_lab.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final s = settings.strings;

    return Scaffold(
      backgroundColor: AppColors.darkBg,
      appBar: AppBar(
        backgroundColor: AppColors.darkBg,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: AppColors.textPrimary,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          s.settings,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _SettingSection(
            icon: Icons.translate_rounded,
            title: s.language,
            child: Row(
              children: [
                _OptionChip(
                  label: s.spanish,
                  selected: settings.language == 'es',
                  onTap: () => settings.setLanguage('es'),
                ),
                const SizedBox(width: 8),
                _OptionChip(
                  label: s.english,
                  selected: settings.language == 'en',
                  onTap: () => settings.setLanguage('en'),
                ),
              ],
            ),
          ),
          _SettingSection(
            icon: Icons.dark_mode_outlined,
            title: s.theme,
            child: Row(
              children: [
                _OptionChip(
                  label: s.darkMode,
                  icon: Icons.dark_mode_rounded,
                  selected: settings.isDark,
                  onTap: () => settings.setDark(true),
                ),
                const SizedBox(width: 8),
                _OptionChip(
                  label: s.lightMode,
                  icon: Icons.light_mode_rounded,
                  selected: !settings.isDark,
                  onTap: () => settings.setDark(false),
                ),
              ],
            ),
          ),
          _SettingSection(
            icon: Icons.attach_money_rounded,
            title: s.currency,
            child: Row(
              children: [
                _OptionChip(
                  label: 'MXN',
                  selected: settings.currency == 'MXN',
                  onTap: () => settings.setCurrency('MXN'),
                ),
                const SizedBox(width: 8),
                _OptionChip(
                  label: 'USD',
                  selected: settings.currency == 'USD',
                  onTap: () => settings.setCurrency('USD'),
                ),
              ],
            ),
          ),
          _SettingSection(
            icon: Icons.face_retouching_natural_outlined,
            title: s.avatar,
            child: Row(
              children: [
                _OptionChip(
                  label: s.avatarFemale,
                  icon: Icons.face_3_outlined,
                  selected: settings.avatarGender == AvatarGender.female,
                  onTap: () => settings.setAvatarGender(AvatarGender.female),
                ),
                const SizedBox(width: 8),
                _OptionChip(
                  label: s.avatarMale,
                  icon: Icons.face_6_outlined,
                  selected: settings.avatarGender == AvatarGender.male,
                  onTap: () => settings.setAvatarGender(AvatarGender.male),
                ),
              ],
            ),
          ),
          // Herramienta de diagnóstico del render 3D: solo en desarrollo.
          if (kDebugMode)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.biotech_outlined, size: 16),
                label: const Text('Diagnóstico 3D'),
                onPressed:
                    () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AvatarLab()),
                    ),
              ),
            ),
          _SettingSection(
            icon: Icons.backup_outlined,
            title: s.backup,
            child: _BackupSection(s: s),
          ),
        ],
      ),
    );
  }
}

class _SettingSection extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget child;

  const _SettingSection({
    required this.icon,
    required this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColors.lightPurple, size: 18),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _OptionChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  const _OptionChip({
    required this.label,
    this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color:
                selected
                    ? AppColors.primaryPurple.withValues(alpha: 0.18)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.primaryPurple : AppColors.divider,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 16,
                  color:
                      selected
                          ? AppColors.lightPurple
                          : AppColors.textSecondary,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color:
                      selected
                          ? AppColors.lightPurple
                          : AppColors.textSecondary,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Backup ───────────────────────────────────────────────────────────────────

class _BackupSection extends StatefulWidget {
  final Strings s;
  const _BackupSection({required this.s});

  @override
  State<_BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends State<_BackupSection> {
  bool _busy = false;

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppColors.expenseRed : AppColors.primaryPurple,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final data = await DatabaseService.exportAll();
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final name =
          'mipresupuesto-respaldo-${now.year}${two(now.month)}'
          '${two(now.day)}-${two(now.hour)}${two(now.minute)}.json';
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$name');
      await file.writeAsString(jsonEncode(data));
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          subject: name,
        ),
      );
    } catch (e) {
      _snack('Error: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final s = widget.s;
    final finance = context.read<FinanceProvider>();
    Map<String, dynamic> data;
    try {
      // FileType.any: en Android el filtro por extensión .json no siempre
      // reconoce el tipo; se valida el contenido al leerlo.
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final text = utf8.decode(await files.first.readAsBytes());
      data = Map<String, dynamic>.from(jsonDecode(text) as Map);
      if (data['app'] != 'budgetfy') throw const FormatException();
    } catch (e) {
      _snack(s.backupError, error: true);
      return;
    }
    if (!mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: AppColors.cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              s.restoreTitle,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 18),
            ),
            content: Text(
              s.restoreBody,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(
                  s.cancel,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(
                  s.restore,
                  style: TextStyle(
                    color: AppColors.expenseRed,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      final n = await finance.importBackup(data);
      // El respaldo también trae su catálogo de conceptos.
      if (mounted) await context.read<ConceptProvider>().load();
      if (mounted) await context.read<PantryProvider>().load();
      _snack(s.restoredCount(n));
    } catch (e) {
      _snack('${s.backupError}: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          s.backupHint,
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _export,
                icon: const Icon(Icons.upload_rounded, size: 18),
                label: Text(s.exportBackup),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _import,
                icon: const Icon(Icons.download_rounded, size: 18),
                label: Text(s.importBackup),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
