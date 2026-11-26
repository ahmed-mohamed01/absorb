// Fork-owned: whether a downloaded audiobook is the audio a timing index was
// made for. The player plays a download when there is one, and a download
// made before the server's audio was replaced is another recording: following
// it with the index puts the highlight minutes away from the voice. Pure
// Dart, so it can be tested. See timing_index_narration.dart.

import 'dart:convert';

typedef TimingIndexAudio = List<({int id, double duration})>;

/// Lengths closer than this are the same file: the server and the download
/// round them differently.
const _durationSlack = 2.0;

/// Why the download whose stored session is [sessionData] is not the
/// audiobook [files], in play order; null when nothing says so. The length
/// decides, as it is what puts the highlight off; the file id only when a
/// track has no length.
String? downloadMismatch(String? sessionData, TimingIndexAudio files) {
  Map<String, dynamic> session;
  try {
    session = jsonDecode(sessionData ?? '') as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
  final want = files.fold<double>(0, (s, f) => s + f.duration);
  final tracks = session['audioTracks'];
  if (tracks is! List || tracks.isEmpty) {
    final d = (session['duration'] as num?)?.toDouble();
    if (d != null &&
        d > 0 &&
        (d - want).abs() > _durationSlack * files.length) {
      return 'book is ${d.toStringAsFixed(0)}s, index has ${want.toStringAsFixed(0)}s';
    }
    return null;
  }
  if (tracks.length != files.length)
    return '${tracks.length} files, index has ${files.length}';
  for (var i = 0; i < files.length; i++) {
    final t = tracks[i];
    if (t is! Map) continue;
    final d = (t['duration'] as num?)?.toDouble();
    if (d != null && d > 0) {
      if ((d - files[i].duration).abs() > _durationSlack) {
        return 'file ${i + 1} is ${d.toStringAsFixed(0)}s, index has ${files[i].duration.toStringAsFixed(0)}s';
      }
      continue;
    }
    final id = _fileId('${t['contentUrl'] ?? ''}');
    if (id != null && id != files[i].id)
      return 'file ${i + 1} is $id, index has ${files[i].id}';
  }
  return null;
}

/// The file id in an Audiobookshelf-shaped track URL, `/api/items/<book>/file/<id>`.
int? _fileId(String url) {
  final seg =
      Uri.tryParse(url.split('?').first)?.pathSegments ?? const <String>[];
  final at = seg.indexOf('file');
  return at >= 0 && at + 1 < seg.length ? int.tryParse(seg[at + 1]) : null;
}

/// A timing index's version as kept with its narration: it changes when the
/// index, the EPUB or any audio file does, and [timingIndexVersionFiles]
/// reads the audio files back from it. `<index>|<ebook>|<id>:<duration>,...`
String timingIndexVersion({
  required String indexFileId,
  required String indexVersion,
  required String ebookFileId,
  required TimingIndexAudio files,
}) =>
    '$indexFileId:$indexVersion|$ebookFileId|${files.map((f) => '${f.id}:${f.duration}').join(',')}';

/// The audio files a kept copy's [version] (see [timingIndexVersion]) was
/// made for; null when it can't tell.
TimingIndexAudio? timingIndexVersionFiles(String version) {
  final parts = version.split('|');
  if (parts.length < 3) return null;
  final TimingIndexAudio files = [];
  for (final f in parts.last.split(',')) {
    final kv = f.split(':');
    final id = kv.length == 2 ? int.tryParse(kv[0]) : null;
    final d = kv.length == 2 ? double.tryParse(kv[1]) : null;
    if (id == null || d == null) return null;
    files.add((id: id, duration: d));
  }
  return files.isEmpty ? null : files;
}
