// Fork-owned: cover shapes for the offline Home. Online, BookOrbit stamps each
// book's frame on its item (`_forkWithFrame`) and the server gives each
// library a shape (`PlayerSettings.serverRectByLibrary`). Offline neither
// reaches Home, so every cover fell back to square. Pure Dart; see
// FORK_NOTES.md.

import 'dart:convert';

/// The frame saved with a download: `media.coverAspectRatio` on the
/// `libraryItem` in its session data. Null when it has none.
double? forkSavedFrame(String? sessionData) {
  if (sessionData == null || sessionData.isEmpty) return null;
  try {
    final session = jsonDecode(sessionData);
    final item = session is Map ? session['libraryItem'] : null;
    final media = item is Map ? item['media'] : null;
    final frame = media is Map ? media['coverAspectRatio'] : null;
    return frame is num ? frame.toDouble() : null;
  } catch (_) {
    return null;
  }
}

/// Puts each download's saved frame on its offline shelf entity, so offline
/// covers take the shape they have online. [sessionData] is keyed by the
/// download's item id; an entity that already has a frame keeps it.
void forkStampOfflineFrames(
  List<Map<String, dynamic>> entities,
  Map<String, String?> sessionData,
) {
  for (final e in entities) {
    final media = e['media'];
    if (media is! Map || media['coverAspectRatio'] != null) continue;
    final frame = forkSavedFrame(sessionData[e['_absorbingKey'] ?? e['id']]);
    if (frame != null) media['coverAspectRatio'] = frame;
  }
}

/// The server's per-library cover shapes as saved for offline use.
String forkEncodeServerShapes(Map<String, bool> shapes) => jsonEncode(shapes);

/// Reads [forkEncodeServerShapes]' output; anything else is empty.
Map<String, bool> forkDecodeServerShapes(String? raw) {
  if (raw == null || raw.isEmpty) return {};
  try {
    final map = jsonDecode(raw);
    if (map is! Map) return {};
    return {
      for (final e in map.entries)
        if (e.value is bool) '${e.key}': e.value as bool,
    };
  } catch (_) {
    return {};
  }
}
