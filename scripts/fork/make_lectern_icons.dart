// Draws every app icon picture with Lectern's book stand
// (lib/utils/fork/lectern_glyph.dart), in place of
// scripts/make_app_icons.dart, whose bars it can't draw. Run from the repo
// root after changing the glyph or the palette:
//
//   dart run scripts/fork/make_lectern_icons.dart
//
// It writes the same files upstream's script does (iOS main, dark, tinted
// and color icons, the Android color icons, the dev build's Aurora icons)
// plus the ones upstream made with flutter_launcher_icons and
// flutter_native_splash: the main Android icon, the splash screens, the iOS
// launch image, the notification icon and assets/icon. Sizes come from the
// files already there; the Contents.json and XML files are left as they are.
import 'dart:io';
import 'dart:math' as math;

import 'package:absorb/utils/app_icon_palette.dart';
import 'package:absorb/utils/fork/lectern_glyph.dart';
import 'package:image/image.dart' as img;

const _ios = 'ios/Runner/Assets.xcassets';
const _res = 'android/app/src/main/res';
const _devRes = 'android/app/src/dev/res';
const _densities = {
  'mdpi': 1.0,
  'hdpi': 1.5,
  'xhdpi': 2.0,
  'xxhdpi': 3.0,
  'xxxhdpi': 4.0,
};

/// The Android adaptive foreground's scale, as upstream's script draws its
/// bars into the 108dp canvas.
const _foregroundScale = 0.375 * 1024 / 432;

/// Splash and launch pictures are masked to a circle two thirds of their
/// width across; the glyph stays a little inside it.
const _circleFraction = 0.328;

void main() {
  if (!File('pubspec.yaml').existsSync() || !Directory(_res).existsSync()) {
    stderr.writeln('Run this from the repo root.');
    exit(1);
  }
  final classic = appIconOptions.first;
  const black = 0xFF000000;
  const tinted = AppIconOption('tinted', black, 0xFFFFFFFF, black);

  // iOS: one full-bleed 1024 picture each; iOS rounds the corners.
  _png('$_ios/AppIcon.appiconset/AppIcon.png', _full(1024, classic));
  _png(
    '$_ios/AppIcon.appiconset/AppIcon-Dark.png',
    _full(1024, classic, background: black),
  );
  _png('$_ios/AppIcon.appiconset/AppIcon-Tinted.png', _full(1024, tinted));
  for (final o in appIconOptions.skip(1)) {
    _png(
      '$_ios/AppIcon-${o.id}.appiconset/AppIcon-${o.id}.png',
      _full(1024, o),
    );
  }
  _png('ios/DevIcon/AppIcon.png', _full(1024, appIconAurora));
  _png(
    'ios/DevIcon/AppIcon-Dark.png',
    _full(1024, appIconAurora, background: black),
  );
  for (final f in [
    'LaunchImage.png',
    'LaunchImage@2x.png',
    'LaunchImage@3x.png',
  ]) {
    _redraw(
      '$_ios/LaunchImage.imageset/$f',
      (w, h) => _inCircle(w, h, classic),
    );
  }

  // Android: each color an adaptive foreground plus a plain rounded picture
  // for Android older than 8.
  for (final e in _densities.entries) {
    final canvas = (108 * e.value).round();
    final legacy = (48 * e.value).round();
    for (final o in appIconOptions.skip(1)) {
      _png(
        '$_res/drawable-${e.key}/ic_launcher_${o.id}_foreground.png',
        _foreground(canvas, o),
      );
      _png(
        '$_res/mipmap-${e.key}/ic_launcher_${o.id}.png',
        _rounded(_full(legacy, o)),
      );
    }
    _redraw(
      '$_res/drawable-${e.key}/ic_launcher_foreground.png',
      (w, _) => _foreground(w, classic),
    );
    _redraw(
      '$_res/mipmap-${e.key}/ic_launcher.png',
      (w, _) => _rounded(_full(w, classic)),
    );
    _redraw(
      '$_devRes/drawable-${e.key}/ic_launcher_foreground.png',
      (w, _) => _foreground(w, appIconAurora),
    );
    for (final dir in ['drawable', 'drawable-night']) {
      for (final name in ['splash.png', 'android12splash.png']) {
        _redraw(
          '$_res/$dir-${e.key}/$name',
          (w, h) => _inCircle(w, h, classic),
        );
      }
    }
  }
  // Android draws a notification icon from its alpha alone, in white.
  _redraw('$_res/drawable/ic_notification.png', (w, h) {
    final fit = 0.9 * math.min(w, h) / _extent().size;
    return _render(w, h, classic, scale: fit, solid: 0xFFFFFFFF);
  });

  _redraw(
    '$_res/drawable-xhdpi/tv_banner.png',
    (w, h) => _tvBanner(w, h, classic),
  );

  _png('assets/icon/app_icon.png', _rounded(_full(1024, classic)));
  _png('assets/icon/app_icon_foreground.png', _foreground(1024, classic));
  _redraw('assets/icon/splash_logo.png', (w, h) => _inCircle(w, h, classic));
  stdout.writeln('Done.');
}

/// The whole icon on [o]'s background (or [background]), [size] pixels.
img.Image _full(int size, AppIconOption o, {int? background}) => _render(
  size,
  size,
  o,
  scale: size / 1024,
  background: background ?? o.background,
);

img.Image _foreground(int size, AppIconOption o) =>
    _render(size, size, o, scale: _foregroundScale * size / 1024);

img.Image _inCircle(int w, int h, AppIconOption o) => _render(
  w,
  h,
  o,
  scale: _circleFraction * math.min(w, h) / _extent().radius,
);

/// How far the glyph reaches from the icon's center, and the larger side of
/// its box, in the 1024 layout.
({double radius, double size}) _extent() {
  var r = 0.0;
  var x0 = 1024.0, x1 = 0.0, y0 = 1024.0, y1 = 0.0;
  for (final l in forkLecternLoops) {
    for (final p in l) {
      r = math.max(
        r,
        math.sqrt(math.pow(p.x - 512, 2) + math.pow(p.y - 512, 2)),
      );
      x0 = math.min(x0, p.x);
      x1 = math.max(x1, p.x);
      y0 = math.min(y0, p.y);
      y1 = math.max(y1, p.y);
    }
  }
  return (radius: r, size: math.max(x1 - x0, y1 - y0));
}

/// Draws the glyph centered in a [w] by [h] picture, the 1024 layout scaled
/// by [scale], in [o]'s ink (or [solid]). Each pixel takes 4 by 4 samples,
/// so edges are smooth. With no [background] the picture is transparent
/// around the glyph.
img.Image _render(
  int w,
  int h,
  AppIconOption o, {
  required double scale,
  int? background,
  int? solid,
}) {
  const n = 4;
  const all = n * n;
  final ink = solid ?? forkLecternInk(o);
  final loops = [
    for (final l in forkLecternLoops)
      [
        for (final p in l)
          (x: w / 2 + (p.x - 512) * scale, y: h / 2 + (p.y - 512) * scale),
      ],
  ];

  final pic = img.Image(width: w, height: h, numChannels: 4);
  final covered = List<int>.filled(w, 0);
  final crossings = <double>[];
  for (var y = 0; y < h; y++) {
    covered.fillRange(0, w, 0);
    for (var j = 0; j < n; j++) {
      final sy = y + (j + 0.5) / n;
      crossings.clear();
      for (final pts in loops) {
        for (var i = 0; i < pts.length; i++) {
          final a = pts[i], b = pts[(i + 1) % pts.length];
          if ((a.y <= sy && sy < b.y) || (b.y <= sy && sy < a.y)) {
            crossings.add(a.x + (sy - a.y) * (b.x - a.x) / (b.y - a.y));
          }
        }
      }
      crossings.sort();
      for (var i = 0; i + 1 < crossings.length; i += 2) {
        final from = math.max(0, (crossings[i] * n - 0.5).ceil());
        final to = math.min(w * n, (crossings[i + 1] * n - 0.5).ceil());
        for (var k = from; k < to; k++) {
          covered[k ~/ n]++;
        }
      }
    }
    for (var x = 0; x < w; x++) {
      final c = covered[x];
      if (background != null) {
        final color = mixArgb(background, ink, c / all);
        pic.setPixelRgba(
          x,
          y,
          (color >> 16) & 0xFF,
          (color >> 8) & 0xFF,
          color & 0xFF,
          255,
        );
      } else {
        pic.setPixelRgba(
          x,
          y,
          (ink >> 16) & 0xFF,
          (ink >> 8) & 0xFF,
          ink & 0xFF,
          (255 * c / all).round(),
        );
      }
    }
  }
  return pic;
}

/// The Android TV home screen banner: the stand beside the name, on the
/// dark ground upstream's banner uses.
img.Image _tvBanner(int w, int h, AppIconOption o) {
  const ground = 0xFF151515;
  final pic = img.Image(width: w, height: h, numChannels: 4)
    ..clear(img.ColorRgba8(0x15, 0x15, 0x15, 255));
  final side = (h * 0.5).round();
  final glyph = _render(
    side,
    side,
    o,
    scale: side / _extent().size,
    background: ground,
  );
  final font = img.arial48;
  const name = 'Lectern';
  final textWidth = name.codeUnits.fold<int>(
    0,
    (sum, c) => sum + (font.characters[c]?.xAdvance ?? 0),
  );
  const gap = 18;
  final left = (w - side - gap - textWidth) ~/ 2;
  img.compositeImage(pic, glyph, dstX: left, dstY: (h - side) ~/ 2);
  img.drawString(
    pic,
    name,
    font: font,
    x: left + side + gap,
    y: (h - font.lineHeight) ~/ 2,
    color: img.ColorRgba8(0xF2, 0xF2, 0xF2, 255),
  );
  return pic;
}

/// Redraws the picture at [path] at its own size, if it exists.
void _redraw(String path, img.Image Function(int w, int h) draw) {
  final file = File(path);
  if (!file.existsSync()) return;
  final old = img.decodePng(file.readAsBytesSync())!;
  _png(path, draw(old.width, old.height));
}

/// Cuts [pic] to a rounded square, as the launcher pictures are.
img.Image _rounded(img.Image pic) {
  final size = pic.width;
  final r = size * 0.2;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final px = x + 0.5, py = y + 0.5;
      final dx = math.max(0.0, math.max(r - px, px - (size - r)));
      final dy = math.max(0.0, math.max(r - py, py - (size - r)));
      final cover = (r - math.sqrt(dx * dx + dy * dy) + 0.5).clamp(0.0, 1.0);
      final p = pic.getPixel(x, y);
      pic.setPixelRgba(x, y, p.r, p.g, p.b, (p.a * cover).round());
    }
  }
  return pic;
}

void _png(String path, img.Image pic) {
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(img.encodePng(pic));
}
