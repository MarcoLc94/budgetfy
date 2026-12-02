import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../avatar/avatar_controller.dart';
import '../../avatar/avatar_gender.dart';
import '../../core/app_theme.dart';
import '../../providers/settings_provider.dart';
import 'avatar_view.dart';

/// Retrato circular del avatar (cabeza y hombros) en la card de balance.
///
/// Usa el [AvatarController] compartido de la app (un solo modelo cargado
/// para todas las cards) y le pide el avatar elegido en Configuración.
/// Si no hay controlador (p. ej. en pruebas) muestra solo la silueta.
class AvatarBust extends StatelessWidget {
  final double size;

  /// Nivel financiero −3…+3. Aún sin uso: los estados llegan en otra fase.
  final int level;

  /// Al tocarlo (p. ej. abrir la vista del personaje).
  final VoidCallback? onTap;

  const AvatarBust({super.key, this.size = 90, this.level = 0, this.onTap});

  @override
  Widget build(BuildContext context) {
    final placeholder = _Silhouette(size: size);
    AvatarController? controller;
    try {
      controller = context.read<AvatarController>();
    } on ProviderNotFoundException {
      controller = null;
    }
    AvatarGender gender = AvatarGender.female;
    try {
      gender = context.select<SettingsProvider, AvatarGender>(
        (s) => s.avatarGender,
      );
    } on ProviderNotFoundException {
      // Sin ajustes: avatar por defecto.
    }
    if (controller != null) {
      final c = controller;
      // Fuera del build: cargar no debe notificar mientras se construye.
      WidgetsBinding.instance.addPostFrameCallback((_) => c.show(gender));
    }

    final bust = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.heroPill,
        border: Border.all(
          color: AppColors.heroFaint.withValues(alpha: 0.5),
          width: 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child:
          controller == null
              ? placeholder
              : AvatarView(controller: controller, placeholder: placeholder),
    );
    if (onTap == null) return bust;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: bust,
      ),
    );
  }
}

/// Silueta tenue mientras carga el modelo o si no se pudo cargar.
class _Silhouette extends StatelessWidget {
  final double size;
  const _Silhouette({required this.size});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: const Alignment(0, 1.4),
      child: Icon(
        Icons.person_rounded,
        size: size * 1.05,
        color: Colors.white.withValues(alpha: 0.18),
      ),
    );
  }
}
