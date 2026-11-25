/// Modelo base del avatar. Cada uno es un archivo GLB distinto que el build
/// hook de flutter_scene convierte al compilar (ver hook/build.dart).
enum AvatarGender {
  female('assets/avatars/avatar_female.glb'),
  male('assets/avatars/avatar_male.glb');

  const AvatarGender(this.assetPath);

  /// Ruta de origen del modelo; `loadScene` la resuelve al archivo generado.
  final String assetPath;
}
