import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';

import '../../avatar/avatar_controller.dart';

/// Dibuja la escena de un [AvatarController] con fondo transparente.
///
/// Solo dibuja cuadros cuando hace falta: se pausa si la app pasa a segundo
/// plano o si el widget queda fuera de la pantalla (scroll o PageView). Si
/// otra ruta lo tapa, Flutter ya silencia el ticker de [SceneView].
class AvatarView extends StatefulWidget {
  final AvatarController controller;

  /// Lo que se ve mientras carga o si no se pudo cargar.
  final Widget placeholder;

  /// Tope de cuadros por segundo (un idle no necesita 60/120).
  final double maxFrameRate;

  /// Encuadre de cuerpo completo en vez del retrato de busto.
  final bool fullBody;

  const AvatarView({
    super.key,
    required this.controller,
    required this.placeholder,
    this.maxFrameRate = 30,
    this.fullBody = false,
  });

  @override
  State<AvatarView> createState() => _AvatarViewState();
}

class _AvatarViewState extends State<AvatarView> with WidgetsBindingObserver {
  bool _appActive = true;
  bool _onScreen = true;
  final List<ScrollPosition> _positions = [];

  bool get _shouldTick => _appActive && _onScreen;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appActive =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkOnScreen());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listenToScrollables();
  }

  /// Escucha a todos los Scrollable ancestros (la lista vertical y el
  /// PageView horizontal de la card) para saber si el avatar sigue visible.
  void _listenToScrollables() {
    for (final p in _positions) {
      p.removeListener(_checkOnScreen);
    }
    _positions.clear();
    BuildContext? ctx = context;
    while (ctx != null) {
      final scrollable = Scrollable.maybeOf(ctx);
      if (scrollable == null) break;
      _positions.add(scrollable.position..addListener(_checkOnScreen));
      ctx = scrollable.context;
    }
  }

  void _checkOnScreen() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final screen = Offset.zero & MediaQuery.sizeOf(context);
    final visible = rect.overlaps(screen);
    if (visible != _onScreen) setState(() => _onScreen = visible);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active != _appActive) setState(() => _appActive = active);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final p in _positions) {
      p.removeListener(_checkOnScreen);
    }
    _positions.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final scene = c.scene;
        switch (c.status) {
          case AvatarStatus.ready when scene != null:
            return SceneView(
              scene,
              camera: widget.fullBody ? c.fullBodyCamera : c.camera,
              autoTick: _shouldTick,
              maxFrameRate: widget.maxFrameRate,
              loadingBuilder: (context, progress) => widget.placeholder,
              errorBuilder:
                  (context, error, retry) =>
                      _Retry(onTap: retry, child: widget.placeholder),
            );
          case AvatarStatus.error:
            return _Retry(onTap: c.retry, child: widget.placeholder);
          case AvatarStatus.loading:
            return Stack(
              alignment: Alignment.center,
              children: [
                widget.placeholder,
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: Colors.white54,
                  ),
                ),
              ],
            );
          default:
            return widget.placeholder;
        }
      },
    );
  }
}

/// Placeholder tocable para reintentar después de un error.
class _Retry extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;
  const _Retry({required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Stack(
        alignment: Alignment.center,
        children: [
          child,
          const Icon(Icons.refresh_rounded, size: 16, color: Colors.white54),
        ],
      ),
    );
  }
}
