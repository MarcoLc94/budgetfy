import 'package:flutter/material.dart';

/// Retrato circular del avatar (cabeza y hombros) que va en la card de
/// balance. Por ahora es un marcador vacío; aquí se conectará el modelo 3D
/// (ver docs/avatar_3d_spec.md, sección "Retrato para la card") y recibirá
/// el nivel financiero (−3…+3) para su estado.
class AvatarBust extends StatelessWidget {
  final double size;

  /// Nivel financiero −3…+3 (aún sin uso hasta integrar el modelo).
  final int level;

  const AvatarBust({super.key, this.size = 60, this.level = 0});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black26,
        border: Border.all(color: Colors.white30, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      // Silueta tenue de cabeza y hombros mientras no hay modelo.
      child: Align(
        alignment: const Alignment(0, 1.4),
        child: Icon(
          Icons.person_rounded,
          size: size * 1.05,
          color: Colors.white.withValues(alpha: 0.18),
        ),
      ),
    );
  }
}
