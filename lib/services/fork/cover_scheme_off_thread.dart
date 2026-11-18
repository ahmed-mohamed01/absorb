import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
// Flutter's own colour maths, which `ColorScheme.fromImageProvider` uses; it
// comes with the SDK, so it isn't listed in pubspec.yaml.
// ignore: depend_on_referenced_packages
import 'package:material_color_utilities/material_color_utilities.dart';

// Fork-owned. See FORK_NOTES.md.

/// `ColorScheme.fromImageProvider(provider: provider, brightness:
/// brightness)`, with the colour counting on a background isolate.
/// Flutter's version counts on the UI thread: each time the player opened
/// it held the thread for about 150 ms, twice, and the opening morph froze
/// then jumped. The seed is remembered per cover, so a cover seen before
/// gets its scheme at once.
Future<ColorScheme> forkCoverScheme(
  ImageProvider provider,
  Brightness brightness,
) async {
  final key = await _seedKey(provider);
  final seed = await (_seeds[key] ??= _seed(provider).catchError((Object e) {
    // Not remembered when it fails, so the next open tries again.
    _seeds.remove(key);
    throw e;
  }));
  if (_seeds.length > 48) _seeds.remove(_seeds.keys.first);
  return ColorScheme.fromSeed(seedColor: Color(seed), brightness: brightness);
}

final _seeds = <Object, Future<int>>{};

/// What a seed is remembered by: the provider, and for a downloaded cover
/// also the file's last change, since downloads rewrite `cover.jpg` in
/// place (a better copy, or a re-download) and a [FileImage] is equal by
/// path alone.
Future<Object> _seedKey(ImageProvider provider) async {
  if (provider is! FileImage) return provider;
  try {
    return (provider, (await provider.file.stat()).modified);
  } catch (_) {
    return provider;
  }
}

/// The cover's seed colour, found as Flutter finds it: the cover drawn at
/// most 112 px on a side, its pixels quantized to 128 colours, the best
/// scored one.
Future<int> _seed(ImageProvider provider) async {
  final scaled = await _scaled(provider);
  try {
    final bytes = await scaled.toByteData();
    if (bytes == null) throw StateError('No pixels for the cover');
    return await compute(forkSeedFromAbgr, bytes.buffer.asUint32List());
  } finally {
    scaled.dispose();
  }
}

/// The seed colour (ARGB) of [pixels], RGBA bytes read as little-endian
/// words (ABGR), as `ColorScheme.fromImageProvider` scores them.
@visibleForTesting
Future<int> forkSeedFromAbgr(Uint32List pixels) async {
  final result = await QuantizerCelebi().quantize(
    pixels,
    128,
    returnInputPixelToClusterPixel: true,
  );
  final counts = result.colorToCount.map(
    (abgr, n) => MapEntry(_argbFromAbgr(abgr), n),
  );
  return Score.score(counts, desired: 1).first;
}

int _argbFromAbgr(int abgr) {
  final r = (abgr & 0x00FF0000) >> 16;
  final b = abgr & 0x000000FF;
  return (abgr & 0xFF00FF00) | (b << 16) | r;
}

/// The cover drawn as Flutter's `_imageProviderToScaled` draws it: fitted in
/// 112 px with no filtering. Drawing and reading back run on the raster
/// thread.
Future<ui.Image> _scaled(ImageProvider provider) async {
  const maxDimension = 112.0;
  final image = await _firstImage(
    provider.resolve(
      const ImageConfiguration(size: Size(maxDimension, maxDimension)),
    ),
  );
  try {
    final w = image.width.toDouble();
    final h = image.height.toDouble();
    var paintW = w;
    var paintH = h;
    if (w > maxDimension || h > maxDimension) {
      paintW = w > h ? maxDimension : maxDimension / h * w;
      paintH = h > w ? maxDimension : maxDimension / w * h;
    }
    final recorder = ui.PictureRecorder();
    paintImage(
      canvas: Canvas(recorder),
      rect: Rect.fromLTRB(0, 0, paintW, paintH),
      image: image,
      filterQuality: FilterQuality.none,
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(paintW.toInt(), paintH.toInt());
    } finally {
      picture.dispose();
    }
  } finally {
    image.dispose();
  }
}

/// The stream's first image, which the caller disposes; later frames are
/// dropped. Times out as Flutter's does, after 5 s.
Future<ui.Image> _firstImage(ImageStream stream) {
  final done = Completer<ui.Image>();
  final listener = ImageStreamListener(
    (info, _) {
      if (done.isCompleted) {
        info.dispose();
      } else {
        done.complete(info.image.clone());
        info.dispose();
      }
    },
    onError: (Object e, StackTrace? s) {
      if (!done.isCompleted) done.completeError(e, s);
    },
  );
  stream.addListener(listener);
  return done.future
      .timeout(const Duration(seconds: 5))
      .whenComplete(() => stream.removeListener(listener));
}
