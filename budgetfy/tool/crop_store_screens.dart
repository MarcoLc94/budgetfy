// Recorta capturas del teléfono para Play Store (proporción ≤ 2:1): quita la
// barra de estado y la de navegación. Uso:
//   dart run tool/crop_store_screens.dart <salida_dir> <top_px> <bottom_px> img1 img2 ...
import 'dart:io';
import 'package:image/image.dart' as img;

void main(List<String> a) {
  final out = a[0], top = int.parse(a[1]), bottom = int.parse(a[2]);
  var n = 1;
  for (final p in a.skip(3)) {
    final src = img.decodeImage(File(p).readAsBytesSync())!;
    final c = img.copyCrop(src, x: 0, y: top, width: src.width, height: src.height - top - bottom);
    File('$out/captura-$n.png').writeAsBytesSync(img.encodePng(c));
    stdout.writeln('captura-$n.png ${c.width}x${c.height} (${(c.height / c.width).toStringAsFixed(2)}:1)');
    n++;
  }
}
