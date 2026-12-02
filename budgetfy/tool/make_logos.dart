// Prepara los logos de assets/logo a partir de los originales:
//   dart run tool/make_logos.dart <icono_fondo_blanco.png> <logo_transparente.png>
//
// - Ícono: quita el fondo blanco conservando el borde blanco tipo sticker.
//   Fondo y borde son del mismo blanco, así que no se separan por color: se
//   toma lo que NO es blanco (dibujo y contorno) y se le suma alrededor el
//   ancho del borde; lo que queda más lejos se vuelve transparente.
// - Logo con texto: ya es transparente; se quitan motitas sueltas que deja
//   el recorte (componentes pequeños y separados del dibujo).
import 'dart:io';
import 'dart:math' as math;
import 'package:image/image.dart' as img;

void main(List<String> args) {
  final icon = img.decodePng(File(args[0]).readAsBytesSync())!;
  File('assets/logo/mipresupuesto_icon.png')
      .writeAsBytesSync(img.encodePng(_cutStickerBackground(icon, border: 35)));
  final logo = img.decodePng(File(args[1]).readAsBytesSync())!;
  File('assets/logo/mipresupuesto_logo.png')
      .writeAsBytesSync(img.encodePng(_removeSpecks(logo, minPixels: 400)));
  stdout.writeln('listo');
}

img.Image _cutStickerBackground(img.Image src, {required double border}) {
  final w = src.width, h = src.height;
  final out = img.Image(width: w, height: h, numChannels: 4);
  // Distancia (chaflán 3-4) de cada píxel al dibujo más cercano.
  const inf = 1 << 30;
  final d = List<int>.filled(w * h, inf);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final c = src.getPixel(x, y);
      final m = math.min(c.r, math.min(c.g, c.b));
      if (m < 230) d[y * w + x] = 0;
    }
  }
  int at(int x, int y) => (x < 0 || y < 0 || x >= w || y >= h) ? inf : d[y * w + x];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var v = d[y * w + x];
      v = math.min(v, at(x - 1, y) + 3);
      v = math.min(v, at(x, y - 1) + 3);
      v = math.min(v, at(x - 1, y - 1) + 4);
      v = math.min(v, at(x + 1, y - 1) + 4);
      d[y * w + x] = v;
    }
  }
  for (var y = h - 1; y >= 0; y--) {
    for (var x = w - 1; x >= 0; x--) {
      var v = d[y * w + x];
      v = math.min(v, at(x + 1, y) + 3);
      v = math.min(v, at(x, y + 1) + 3);
      v = math.min(v, at(x + 1, y + 1) + 4);
      v = math.min(v, at(x - 1, y + 1) + 4);
      d[y * w + x] = v;
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final c = src.getPixel(x, y);
      final dist = d[y * w + x] / 3.0;
      // Borde suave de ~1.5 px para que no se vea serrado.
      final a = ((border + 1.5 - dist) / 1.5).clamp(0.0, 1.0);
      out.setPixelRgba(x, y, c.r, c.g, c.b, (a * 255).round());
    }
  }
  return out;
}

img.Image _removeSpecks(img.Image src, {required int minPixels}) {
  final w = src.width, h = src.height;
  final out = src.convert(numChannels: 4);
  final seen = List<bool>.filled(w * h, false);
  bool solid(int x, int y) => out.getPixel(x, y).a > 16;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (seen[y * w + x] || !solid(x, y)) continue;
      final comp = <int>[];
      final stack = [y * w + x];
      seen[y * w + x] = true;
      while (stack.isNotEmpty) {
        final i = stack.removeLast();
        comp.add(i);
        final cx = i % w, cy = i ~/ w;
        for (final (nx, ny) in [(cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)]) {
          if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
          final j = ny * w + nx;
          if (!seen[j] && solid(nx, ny)) {
            seen[j] = true;
            stack.add(j);
          }
        }
      }
      if (comp.length < minPixels) {
        for (final i in comp) {
          out.setPixelRgba(i % w, i ~/ w, 0, 0, 0, 0);
        }
      }
    }
  }
  // Restos casi invisibles alrededor del recorte.
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (out.getPixel(x, y).a <= 16) out.setPixelRgba(x, y, 0, 0, 0, 0);
    }
  }
  return out;
}
