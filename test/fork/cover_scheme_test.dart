import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:absorb/services/fork/cover_scheme_off_thread.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Under 112 px, and over it both ways, so the scaling is checked too.
  for (final (w, h) in [(64, 96), (300, 180), (180, 300)]) {
    testWidgets(
      'the off-thread scheme matches Flutter\'s for a ${w}x$h cover',
      (tester) async {
        final provider = MemoryImage(await _png(tester, _cover(w, h), w, h));
        for (final brightness in Brightness.values) {
          final ours = await tester.runAsync(
            () => forkCoverScheme(provider, brightness),
          );
          final theirs = await tester.runAsync(
            () => ColorScheme.fromImageProvider(
              provider: provider,
              brightness: brightness,
            ),
          );
          expect(ours!.primary, theirs!.primary);
          expect(ours.surface, theirs.surface);
          expect(ours.secondaryContainer, theirs.secondaryContainer);
          expect(ours.tertiary, theirs.tertiary);
        }
      },
    );
  }

  testWidgets('a download rewritten in place gets its new colours', (
    tester,
  ) async {
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('cover_scheme'),
    );
    addTearDown(() => dir!.deleteSync(recursive: true));
    final file = File('${dir!.path}/cover.jpg');
    final teal = await _png(tester, _cover(40, 40), 40, 40);
    final red = await _png(tester, _cover(40, 40, red: true), 40, 40);

    Future<Color> primaryOf(Uint8List png, DateTime at) async {
      await tester.runAsync(() async {
        await file.writeAsBytes(png);
        await file.setLastModified(at);
      });
      PaintingBinding.instance.imageCache.evict(FileImage(file));
      final s = await tester.runAsync(
        () => forkCoverScheme(FileImage(file), Brightness.dark),
      );
      return s!.primary;
    }

    final before = await primaryOf(teal, DateTime(2026, 1, 1));
    final after = await primaryOf(red, DateTime(2026, 1, 2));
    final expected = await tester.runAsync(
      () => ColorScheme.fromImageProvider(
        provider: MemoryImage(red),
        brightness: Brightness.dark,
      ),
    );
    expect(after, isNot(before));
    expect(after, expected!.primary);
  });
}

/// A "cover": teal with an orange band low down and a thin dark stripe, so
/// how it is scaled changes the colour counts.
Uint8List _cover(int w, int h, {bool red = false}) {
  final rgba = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      final band = y > h * 0.7;
      final stripe = x % 7 == 0;
      final (r, g, b) = red
          ? (0xC0, 0x20, 0x20)
          : stripe
          ? (0x20, 0x20, 0x40)
          : band
          ? (0xE0, 0x70, 0x20)
          : (0x10, 0x80, 0x90);
      rgba[i] = r;
      rgba[i + 1] = g;
      rgba[i + 2] = b;
      rgba[i + 3] = 0xFF;
    }
  }
  return rgba;
}

Future<Uint8List> _png(
  WidgetTester tester,
  Uint8List rgba,
  int w,
  int h,
) async {
  final bytes = await tester.runAsync(() async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: w,
      height: h,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    final image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  });
  return bytes!;
}
