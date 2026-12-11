// Fork-owned: the links and file names behind sharing a BookOrbit book. The
// link is BookOrbit web's own book page, so it opens in a browser for anyone
// on the server; Absorb opens it too when the link is shared into it. Pure
// Dart.
library;

import 'lectern_ids.dart';

// Quotes and brackets end a link: messages wrap links in them.
final _urlInText = RegExp('https?://[^\\s<>"\'«»“”‘’]+', caseSensitive: false);
final _trailing = RegExp(r'[).,;:!?\]}。、，！？]+$');
final _bookPath = RegExp(r'^(.*)/book/(\d+)/?$');
final _notNameChar = RegExp(r'[^\p{L}\p{N}\p{M}\s-]', unicode: true);
final _ext = RegExp(r'^\.[a-z0-9]{1,5}$');

/// How long after the share target hands a link over it still counts as
/// new. Android replays a dead task's first intent when it is reopened, so
/// an older link is that replay, not something the user just shared.
const kFreshShareWindow = Duration(minutes: 2);

/// The server's root as a link may show it: no user info, query or fragment,
/// and no trailing slash on the path.
Uri _root(Uri u) {
  var path = u.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return Uri(scheme: u.scheme.toLowerCase(), host: u.host.toLowerCase(), port: u.hasPort ? u.port : null, path: path);
}

/// BookOrbit web's page for [bookId] on the server at [baseUrl]. Pass the
/// account's main address, never the Local Server one: the link leaves the
/// home network.
Uri bookShareUrl(String baseUrl, String bookId) {
  final root = _root(Uri.parse(baseUrl));
  return root.replace(path: '${root.path}/book/$bookId');
}

/// The message shared with the link: "Title by Author", then the link.
String bookShareText(String title, String? author, Uri url) {
  final who = author?.trim() ?? '';
  return '${who.isEmpty ? title : '$title by $who'}\n$url';
}

/// The first BookOrbit book link in [text]: the server it is on and the
/// book's id. Null when there is none.
({Uri server, String bookId})? parseBookShareLink(String text) {
  for (final m in _urlInText.allMatches(text)) {
    final raw = m.group(0)!.replaceAll(_trailing, '');
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) continue;
    final path = _bookPath.firstMatch(uri.path);
    if (path == null) continue;
    return (server: _root(uri.replace(path: path.group(1))), bookId: path.group(2)!);
  }
  return null;
}

/// Whether two server addresses reach the same BookOrbit: host and port
/// (Uri leaves the scheme's default port out) and sub-path, ignoring case
/// and http versus https, since a server is often reached through both.
bool sameServer(Uri a, Uri b) {
  final ra = _root(a), rb = _root(b);
  int? port(Uri u) => u.hasPort ? u.port : null;
  return ra.host == rb.host && port(ra) == port(rb) && ra.path == rb.path;
}

/// Whether [server] is any of the account's addresses (its main one and its
/// Local Server one); null and empty addresses are skipped.
bool onServer(Uri server, Iterable<String?> addresses) => addresses.any((a) {
      if (a == null || a.trim().isEmpty) return false;
      final uri = Uri.tryParse(a.trim());
      return uri != null && uri.host.isNotEmpty && sameServer(server, uri);
    });

/// The text another app shared into Absorb, which the Android share target
/// forwards as `lectern://book?link=<text>&t=<ms>`.
String? sharedTextFromAppLink(Uri uri) {
  if (uri.scheme != forkScheme || uri.host != 'book') return null;
  final text = uri.queryParameters['link'];
  return (text == null || text.isEmpty) ? null : text;
}

/// Whether the share target handed [uri] over within [kFreshShareWindow] of
/// [now]. A link with no time did not come from the share target.
bool isFreshAppLink(Uri uri, DateTime now) {
  final ms = int.tryParse(uri.queryParameters['t'] ?? '');
  if (ms == null) return false;
  final age = now.difference(DateTime.fromMillisecondsSinceEpoch(ms));
  return age < kFreshShareWindow && age > -kFreshShareWindow;
}

/// The name a shared ebook goes out under: the title in any script, without
/// path or other odd characters, and a short plain extension (else .epub).
String shareFileName(String title, String ext) {
  final name = title.replaceAll(_notNameChar, '').replaceAll(RegExp(r'\s+'), ' ').trim();
  final e = ext.toLowerCase();
  return '${name.isEmpty ? 'book' : name}${_ext.hasMatch(e) ? e : '.epub'}';
}

/// "EPUB, 1.2 MB" under the file switch; null when nothing is known.
String? shareFileDetail(String ext, int? bytes) {
  final format = ext.replaceFirst('.', '').toUpperCase();
  final size = bytes != null && bytes > 0 ? '${(bytes / (1 << 20)).toStringAsFixed(1)} MB' : null;
  final parts = [if (format.isNotEmpty) format, if (size != null) size];
  return parts.isEmpty ? null : parts.join(', ');
}

/// The shared link waiting for the account to finish loading. Only the
/// newest one is kept, so a burst of shares opens one book.
class ShareLinkQueue {
  String? _pending;

  bool get waiting => _pending != null;

  /// Takes [text]; returns it when it can open now, null while it waits.
  String? offer(String text, {required bool loading}) {
    _pending = text;
    return take(loading: loading);
  }

  /// The waiting link once loading has finished, given out once.
  String? take({required bool loading}) {
    if (loading) return null;
    final text = _pending;
    _pending = null;
    return text;
  }
}
