import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../avatar/avatar_controller.dart';
import '../avatar/avatar_gender.dart';
import '../core/app_theme.dart';
import '../core/avatar_strings.dart';
import '../providers/settings_provider.dart';
import '../widgets/avatar/avatar_view.dart';

/// Editor del personaje: el personaje a la izquierda y, a la derecha, un
/// selector lateral por prenda (gorro, playera, pantalones, calzado). Aún no
/// hay modelos 3D de ropa, así que los selectores están deshabilitados.
/// Abajo: nombre y personaje (femenino/masculino).
class AvatarEditScreen extends StatefulWidget {
  const AvatarEditScreen({super.key});

  @override
  State<AvatarEditScreen> createState() => _AvatarEditScreenState();
}

class _AvatarEditScreenState extends State<AvatarEditScreen> {
  late final TextEditingController _name = TextEditingController(
    text: context.read<SettingsProvider>().alias,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _saveName() async {
    final settings = context.read<SettingsProvider>();
    if (_name.text.trim() != settings.alias) {
      await settings.setAlias(_name.text);
    }
  }

  Future<void> _setGender(AvatarGender g) async {
    final controller = context.read<AvatarController>();
    await context.read<SettingsProvider>().setAvatarGender(g);
    await controller.show(g);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final s = settings.strings;
    final controller = context.read<AvatarController>();

    return PopScope(
      onPopInvokedWithResult: (_, _) => _saveName(),
      child: Scaffold(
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
            s.avatarEdit,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 5,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            gradient: RadialGradient(
                              center: const Alignment(0, 0.1),
                              radius: 0.9,
                              colors: [
                                AppColors.primaryPurple.withValues(alpha: 0.35),
                                AppColors.darkBg,
                              ],
                            ),
                          ),
                          child: AvatarView(
                            controller: controller,
                            fullBody: true,
                            placeholder: Center(
                              child: Icon(
                                Icons.person_rounded,
                                size: 120,
                                color: Colors.white.withValues(alpha: 0.12),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 5,
                        child: LayoutBuilder(
                          builder:
                              (context, box) => SingleChildScrollView(
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: box.maxHeight,
                                  ),
                                  child: Column(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceEvenly,
                                    children: [
                                      _OutfitSelector(
                                        icon: Icons.face_retouching_natural,
                                        label: s.outfitHat,
                                      ),
                                      _OutfitSelector(
                                        icon: Icons.checkroom_rounded,
                                        label: s.outfitShirt,
                                      ),
                                      _OutfitSelector(
                                        icon: Icons.straighten_rounded,
                                        label: s.outfitPants,
                                      ),
                                      _OutfitSelector(
                                        icon: Icons.ice_skating_outlined,
                                        label: s.outfitShoes,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceBg,
                  border: Border(top: BorderSide(color: AppColors.divider)),
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      style: TextStyle(color: AppColors.textPrimary),
                      decoration: InputDecoration(
                        labelText: s.avatarName,
                        prefixIcon: Icon(
                          Icons.badge_outlined,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      onSubmitted: (_) => _saveName(),
                    ),
                    const SizedBox(height: 10),
                    GenderPicker(
                      value: settings.avatarGender,
                      onChanged: _setGender,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Selector lateral de una prenda (‹ Básico ›). Deshabilitado mientras no
/// haya modelos 3D de ropa.
class _OutfitSelector extends StatelessWidget {
  final IconData icon;
  final String label;
  const _OutfitSelector({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final muted = AppColors.textSecondary.withValues(alpha: 0.5);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
        decoration: BoxDecoration(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.divider),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: AppColors.textSecondary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: null,
                  icon: Icon(Icons.chevron_left_rounded, color: muted),
                ),
                Expanded(
                  child: Text(
                    s.outfitDefault,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: muted, fontSize: 13),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: null,
                  icon: Icon(Icons.chevron_right_rounded, color: muted),
                ),
              ],
            ),
            Text(s.outfitSoon, style: TextStyle(color: muted, fontSize: 10.5)),
          ],
        ),
      ),
    );
  }
}

/// Femenino / Masculino (se usa en el editor y en la introducción).
class GenderPicker extends StatelessWidget {
  final AvatarGender value;
  final ValueChanged<AvatarGender> onChanged;
  final bool light;

  const GenderPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.light = false,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final text = light ? Colors.white : AppColors.textPrimary;
    return Row(
      children: [
        for (final g in AvatarGender.values) ...[
          if (g != AvatarGender.values.first) const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(g),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 6,
                ),
                decoration: BoxDecoration(
                  color:
                      value == g
                          ? AppColors.mintGreen.withValues(alpha: 0.2)
                          : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color:
                        value == g
                            ? AppColors.mintGreen
                            : text.withValues(alpha: 0.3),
                    width: value == g ? 1.6 : 1,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      g == AvatarGender.female
                          ? Icons.face_3_rounded
                          : Icons.face_rounded,
                      color: value == g ? AppColors.mintGreen : text,
                      size: 20,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          s.genderLabel(g),
                          style: TextStyle(
                            color: value == g ? AppColors.mintGreen : text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
