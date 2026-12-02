import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'avatar_gender.dart';

enum AvatarStatus { idle, loading, ready, error }

/// Controla el avatar 3D: carga el modelo elegido, reproduce su animación
/// idle y calcula el encuadre de retrato. No conoce la interfaz ni las
/// finanzas; las vistas ([AvatarView]) solo lo observan.
///
/// Hay **un solo modelo cargado a la vez**: al cambiar de avatar se libera
/// el anterior antes de cargar el nuevo.
class AvatarController extends ChangeNotifier {
  static const idleClip = 'Idle_Neutral';
  static const portraitCameraNode = 'Camera_Portrait';

  AvatarStatus _status = AvatarStatus.idle;
  AvatarGender? _gender;
  Object? _error;
  Scene? _scene;
  Node? _model;
  String? _loadedPath;
  AnimationClip? _idle;
  PerspectiveCamera _camera = _fallbackCamera();
  PerspectiveCamera _fullBody = _fallbackFullBody();
  int _seq = 0;
  bool _disposed = false;

  AvatarStatus get status => _status;
  AvatarGender? get gender => _gender;
  Object? get error => _error;

  /// Escena lista para un SceneView (solo cuando [status] es ready).
  Scene? get scene => _status == AvatarStatus.ready ? _scene : null;

  /// Cámara de retrato (cabeza y hombros) ajustada a un cuadro 1:1.
  PerspectiveCamera get camera => _camera;

  /// Cámara de cuerpo completo (para una vista vertical).
  PerspectiveCamera get fullBodyCamera => _fullBody;

  /// ¿El modelo trae la animación idle? (los GLB actuales sí).
  bool get hasIdleAnimation => _idle != null;

  /// Muestra [gender]. No hace nada si ya está cargado o cargando.
  Future<void> show(AvatarGender gender) async {
    if (_disposed) return;
    if (gender == _gender &&
        (_status == AvatarStatus.ready || _status == AvatarStatus.loading)) {
      return;
    }
    final seq = ++_seq;
    _gender = gender;
    _error = null;
    _unloadModel();
    _setStatus(AvatarStatus.loading);
    try {
      // Los recursos del motor (shaders) deben estar listos antes de crear
      // la escena o cargar materiales.
      await Scene.initializeStaticResources();
      if (_isStale(seq)) return;
      final scene = _scene ??= _createScene();
      final node = await loadScene(gender.assetPath);
      if (_isStale(seq)) {
        await releaseScene(gender.assetPath);
        return;
      }
      scene.add(node);
      _model = node;
      _loadedPath = gender.assetPath;

      final idle = node.findAnimationByName(idleClip);
      if (idle != null) {
        _idle =
            node.createAnimationClip(idle)
              ..loop = true
              ..play();
      } else {
        debugPrint('Avatar ${gender.name}: no trae la animación $idleClip');
      }
      _camera = portraitCameraFor(node);
      _fullBody = fullBodyCameraFor(node);
      _setStatus(AvatarStatus.ready);
    } catch (e, st) {
      if (_isStale(seq)) return;
      debugPrint('No se pudo cargar el avatar ${gender.name}: $e\n$st');
      _unloadModel();
      _error = e;
      _setStatus(AvatarStatus.error);
    }
  }

  /// Reintenta cargar el avatar actual tras un error.
  Future<void> retry() async {
    final g = _gender;
    if (g == null) return;
    _status = AvatarStatus.idle;
    await show(g);
  }

  bool _isStale(int seq) => _disposed || seq != _seq;

  Scene _createScene() => createAvatarScene();

  /// Escena con la luz y el fondo del avatar (también la usa el laboratorio
  /// de diagnóstico para renderizar igual que la app).
  static Scene createAvatarScene() {
    final scene = Scene();
    // Fondo transparente: sin skybox, solo el personaje sobre la card.
    scene.skybox = null;
    // Luz principal desde arriba y al frente (la cámara está en -Z mirando
    // a +Z); la luz de ambiente la da el mapa de estudio por defecto.
    scene.directionalLight = DirectionalLight(
      direction: vm.Vector3(-0.35, -0.6, 0.7),
      intensity: 2.2,
    );
    return scene;
  }

  /// Encuadre de busto para un círculo: parte de la posición del nodo
  /// `Camera_Portrait` del GLB y abre el campo de visión para que entren la
  /// cabeza completa (con margen) y los hombros. La cámara original es 16:9
  /// y, recortada a cuadrado, cortaba la parte alta de la cabeza.
  static PerspectiveCamera portraitCameraFor(Node model) {
    final camNode = model.getChildByName(portraitCameraNode);
    final eye =
        camNode?.globalTransform.getTranslation() ??
        vm.Vector3(0, 1.474, -1.23);
    final bounds = model.combinedWorldBounds;
    final headTop = bounds?.max.y ?? 1.72;
    final top = headTop + 0.06; // margen sobre el cabello
    final bottom = top - 0.52; // hasta los hombros
    final centerY = (top + bottom) / 2;
    final distance = eye.z.abs() < 0.2 ? 1.23 : eye.z.abs();
    final fov = 2 * math.atan(((top - bottom) / 2) / distance);
    return PerspectiveCamera(
      fovRadiansY: fov,
      position: vm.Vector3(eye.x, centerY, eye.z),
      target: vm.Vector3(eye.x, centerY, 0),
    );
  }

  /// Cuerpo completo: de los pies a la cabeza con margen, centrado en el
  /// modelo y desde el mismo lado que la cámara de retrato (−Z).
  static PerspectiveCamera fullBodyCameraFor(Node model, {double fovY = 0.5}) {
    final bounds = model.combinedWorldBounds;
    final minY = bounds?.min.y ?? 0.0;
    final maxY = bounds?.max.y ?? 1.75;
    final cx = bounds == null ? 0.0 : (bounds.min.x + bounds.max.x) / 2;
    final height = (maxY - minY) * 1.12; // margen arriba y abajo
    final centerY = (minY + maxY) / 2;
    final distance = (height / 2) / math.tan(fovY / 2);
    return PerspectiveCamera(
      fovRadiansY: fovY,
      position: vm.Vector3(cx, centerY, -distance),
      target: vm.Vector3(cx, centerY, 0),
    );
  }

  static PerspectiveCamera _fallbackFullBody() => PerspectiveCamera(
    fovRadiansY: 0.5,
    position: vm.Vector3(0, 0.88, -3.8),
    target: vm.Vector3(0, 0.88, 0),
  );

  static PerspectiveCamera _fallbackCamera() => PerspectiveCamera(
    fovRadiansY: 0.42,
    position: vm.Vector3(0, 1.52, -1.23),
    target: vm.Vector3(0, 1.52, 0),
  );

  void _unloadModel() {
    final model = _model;
    if (model != null) {
      if (_idle != null) model.removeAnimationClip(_idle!);
      _scene?.remove(model);
    }
    final path = _loadedPath;
    if (path != null) releaseScene(path);
    _model = null;
    _idle = null;
    _loadedPath = null;
  }

  void _setStatus(AvatarStatus s) {
    _status = s;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _unloadModel();
    _scene?.dispose();
    _scene = null;
    super.dispose();
  }
}
