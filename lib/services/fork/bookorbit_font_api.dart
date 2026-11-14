part of '../api_service.dart';

// Fork-owned: lists BookOrbit's reader fonts (the administrator's server fonts
// and the account's own uploads) and fetches their files for ReaderFontService
// (reader_font_service.dart). See FORK_NOTES.md.

extension ForkBookOrbitFontApi on BookOrbitApiService {
  /// Every font face on the server, each tagged with `scope` ('server' or
  /// 'user'). A scope the server refuses or lacks is skipped, so an older
  /// server still yields what it has. Throws when neither could be read.
  Future<List<Map<String, dynamic>>> forkFontFaces() async {
    final out = <Map<String, dynamic>>[];
    var anyRead = false;
    for (final (scope, path) in const [('user', '/fonts'), ('server', '/server-fonts')]) {
      try {
        final res = await _boGet(path);
        anyRead = true;
        for (final e in (res is List ? res : const []).whereType<Map>()) {
          out.add({...Map<String, dynamic>.from(e), 'scope': scope});
        }
      } catch (e) {
        debugPrint('[BookOrbit] Fonts not read from $path: $e');
      }
    }
    if (!anyRead) throw Exception('fonts unreachable');
    return out;
  }

  /// One face's file, or null when the server would not hand it over.
  Future<Uint8List?> forkFontFile(String scope, int id) async {
    final base = scope == 'server' ? '/server-fonts' : '/fonts';
    final r = await _authGet(_boUri('$base/$id/file'), timeout: const Duration(seconds: 60));
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) return null;
    return r.bodyBytes;
  }

  /// Stable key for this server, so fonts from two servers never share files.
  String get forkFontOrigin => normalizeServerUrl(baseUrl);
}
