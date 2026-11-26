// Laboratorio de diagnóstico del avatar: Configuración → Avatar →
// «Diagnóstico 3D». Renderiza cada modelo estático, animado y congelado, y
// muestra en pantalla los pesos de morph, la rotación de los huesos y la
// cámara, para comparar contra un render de referencia del GLB.
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';

import '../avatar/avatar_controller.dart';
import '../avatar/avatar_gender.dart';

/// Líneas del reporte (se muestran en pantalla y en la consola).
final _report = ValueNotifier<List<String>>([]);
void _log(String line) {
  debugPrint(line);
  _report.value = [..._report.value, line];
}

enum LabMode { estatico, animado, congelado }

class AvatarLab extends StatelessWidget {
  const AvatarLab({super.key});

  @override
  Widget build(BuildContext context) {
    _report.value = [];
    return Scaffold(
      backgroundColor: const Color(0xFF14141C),
      appBar: AppBar(
        backgroundColor: const Color(0xFF14141C),
        foregroundColor: Colors.white,
        title: const Text('Diagnóstico 3D', style: TextStyle(fontSize: 16)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final g in AvatarGender.values) ...[
              Text(
                g.name,
                style: const TextStyle(color: Colors.white70, fontSize: 16),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in LabMode.values) _LabPanel(gender: g, mode: m),
                ],
              ),
              const SizedBox(height: 16),
            ],
            const Text(
              'Reporte',
              style: TextStyle(color: Colors.white70, fontSize: 16),
            ),
            const SizedBox(height: 6),
            ValueListenableBuilder<List<String>>(
              valueListenable: _report,
              builder:
                  (context, lines, _) => SelectableText(
                    lines.join('\n'),
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 10,
                      fontFamily: 'monospace',
                    ),
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LabPanel extends StatefulWidget {
  final AvatarGender gender;
  final LabMode mode;
  const _LabPanel({required this.gender, required this.mode});

  @override
  State<_LabPanel> createState() => _LabPanelState();
}

class _LabPanelState extends State<_LabPanel> {
  Scene? _scene;
  PerspectiveCamera? _camera;
  String _status = 'cargando…';

  String get _tag => 'LAB ${widget.gender.name}/${widget.mode.name}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await Scene.initializeStaticResources();
      final scene = AvatarController.createAvatarScene();
      final node = await loadScene(widget.gender.assetPath);
      scene.add(node);
      final idle = node.findAnimationByName(AvatarController.idleClip);
      if (widget.mode != LabMode.estatico && idle != null) {
        final clip = node.createAnimationClip(idle)..loop = true;
        if (widget.mode == LabMode.animado) {
          clip.play();
        } else {
          clip.seek(
            2.1,
          ); // máximo giro de cabeza (comparable al render de referencia)
        }
      }
      _camera = AvatarController.portraitCameraFor(node);
      _report(node);
      if (mounted) setState(() => _scene = scene);
    } catch (e) {
      _log('$_tag ERROR $e');
      if (mounted) setState(() => _status = 'error: $e');
    }
  }

  void _report(Node root) {
    _log('$_tag animaciones: ${root.parsedAnimations.map((a) => a.name)}');
    void walk(Node n) {
      final names = n.morphTargetNames;
      if (names.isNotEmpty) {
        _log(
          '$_tag morph ${n.name}: '
          '${Map.fromIterables(names, n.morphWeights ?? const [])}',
        );
      }
      n.children.forEach(walk);
    }

    walk(root);
    for (final bone in ['Head', 'Neck', 'LeftEye', 'RightEye']) {
      final b = root.getChildByName(bone);
      if (b == null) continue;
      final q = b.rotation;
      _log(
        '$_tag hueso $bone rot=(${q.x.toStringAsFixed(4)}, '
        '${q.y.toStringAsFixed(4)}, ${q.z.toStringAsFixed(4)}, '
        '${q.w.toStringAsFixed(4)}) pos=${b.position} esc=${b.scale}',
      );
    }
    final c = _camera!;
    _log(
      '$_tag camara pos=${c.position} target=${c.target} '
      'fovY=${(c.fovRadiansY * 57.2958).toStringAsFixed(1)}°',
    );
    _log('$_tag bounds=${root.combinedWorldBounds}');
  }

  @override
  void dispose() {
    _scene?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    return Column(
      children: [
        Container(
          width: 110,
          height: 110,
          color: const Color(0xFF28283C),
          child:
              scene == null
                  ? Center(
                    child: Text(
                      _status,
                      style: const TextStyle(color: Colors.white54),
                    ),
                  )
                  : SceneView(scene, camera: _camera),
        ),
        const SizedBox(height: 4),
        Text(
          widget.mode == LabMode.congelado ? 'Idle t=2.1s' : widget.mode.name,
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
      ],
    );
  }
}
