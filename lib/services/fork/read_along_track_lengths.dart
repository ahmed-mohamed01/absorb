// Fork-owned: lays a BookOrbit read along on its audio files' real lengths
// (FORK_NOTES.md).
//
// A read along's timings say where each audio file starts only by where its
// last sentence ends. A file with audio after that sentence puts every later
// file early, and evenly stretching the whole timeline to the audiobook's
// length only spreads the error. Measuring each file from the EPUB's own
// headers puts every file back where it starts.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../utils/percent_escapes.dart';
import '../audio_file_duration.dart';
import '../media_overlay.dart';
import '../remote_zip.dart';
import '../scoped_prefs.dart';
import 'track_lengths.dart';

/// Measurements in flight, so two opens of a book share one. Dropped once
/// done: the saved lengths answer after that.
final Map<String, Future<List<double?>?>> _measuring = {};

/// [overlay] on the real lengths of its audio files, read from the EPUB at
/// [epub] and saved. When the EPUB can't be read, [overlay] as it is, and
/// [forget] is called once the caller has kept that, so the next open tries
/// again instead of keeping the unmeasured timeline all session.
Future<MediaOverlay> forkReadAlongOnRealTracks(
  String bookId,
  int fileId,
  MediaOverlay overlay,
  Uri epub,
  Map<String, String> headers,
  http.Client? client, {
  void Function()? forget,
}) async {
  if (kIsWeb || overlay.tracks.length < 2) return overlay;
  final key = 'fork_read_along_tracks_${bookId}_$fileId';
  final measured = await (_measuring[key] ??=
      _lengths(key, overlay, epub, headers, client).whenComplete(() {
        // A block, not an arrow: remove() returns this very future, and
        // whenComplete would wait on it forever.
        _measuring.remove(key);
      }));
  if (measured == null) {
    // A timer, not a microtask: it has to run after the caller's own
    // continuation has cached the result.
    if (forget != null) Timer.run(forget);
    return overlay;
  }
  return overlay.withTrackDurations(measured);
}

/// Null when the EPUB couldn't be read; a null entry for a file that can't
/// be measured (compressed, or headers it can't read).
Future<List<double?>?> _lengths(
  String key,
  MediaOverlay overlay,
  Uri epub,
  Map<String, String> headers,
  http.Client? client,
) async {
  final saved = forkParseTrackLengths(
    await ScopedPrefs.getString(key),
    overlay.tracks.length,
  );
  if (saved != null) return saved;
  try {
    // The shared client stays open: RemoteZip.close would close it.
    final zip = await RemoteZip.open(epub, headers: headers, client: client);
    try {
      final out = await Future.wait([
        for (final t in overlay.tracks) _length(zip, t.href),
      ]);
      debugPrint(
        '[BookOrbit] read along files measured: ${[for (var i = 0; i < out.length; i++) '${out[i]?.toStringAsFixed(2)} '
              '(timings ${overlay.tracks[i].duration.toStringAsFixed(2)})'].join(', ')}',
      );
      await ScopedPrefs.setString(key, jsonEncode(out));
      return out;
    } finally {
      if (client == null) zip.close();
    }
  } catch (e) {
    debugPrint('[BookOrbit] read along files not measured: $e');
    return null;
  }
}

Future<double?> _length(RemoteZip zip, String href) async {
  final plain = undoPathEscapes(href);
  final e =
      zip.entry(href) ??
      zip.entry(plain) ??
      zip.entries.where((e) => MediaOverlay.sameDoc(e.name, plain)).firstOrNull;
  if (e == null || !e.stored) return null;
  final at = await zip.dataOffset(e);
  return audioDuration((o, n) => zip.bytes(at + o, n), e.size);
}
