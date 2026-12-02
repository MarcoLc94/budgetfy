// Genera las imágenes de la ficha de Play Store desde assets/logo:
//   dart run tool/make_store_assets.dart
// - docs/play-store/icon-512.png: ícono 512×512 (billetito sobre morado).
// - docs/play-store/feature-graphic.png: imagen destacada 1024×500.
import 'dart:io';
import 'package:image/image.dart' as img;

const purple = (0x67, 0x3B, 0xB7);
const lavender = (0x9C, 0x68, 0xE0);

img.Image gradient(int w, int h) {
  final out = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final t = (x / w * 0.7 + y / h * 0.3);
      int mix(int a, int b) => (a + (b - a) * t).round();
      out.setPixelRgb(x, y, mix(purple.$1, lavender.$1), mix(purple.$2, lavender.$2),
          mix(purple.$3, lavender.$3));
    }
  }
  return out;
}

void main() {
  final icon = img.decodePng(File('assets/logo/mipresupuesto_icon.png').readAsBytesSync())!;
  final logo = img.decodePng(File('assets/logo/mipresupuesto_logo.png').readAsBytesSync())!;

  final i512 = gradient(512, 512);
  final ic = img.copyResize(icon, width: 430, interpolation: img.Interpolation.cubic);
  img.compositeImage(i512, ic, dstX: (512 - ic.width) ~/ 2, dstY: (512 - ic.height) ~/ 2);
  File('docs/play-store/icon-512.png').writeAsBytesSync(img.encodePng(i512));

  final fg = gradient(1024, 500);
  final lg = img.copyResize(logo, width: 860, interpolation: img.Interpolation.cubic);
  img.compositeImage(fg, lg, dstX: (1024 - lg.width) ~/ 2, dstY: (500 - lg.height) ~/ 2);
  File('docs/play-store/feature-graphic.png').writeAsBytesSync(img.encodePng(fg));
  stdout.writeln('listo');
}
