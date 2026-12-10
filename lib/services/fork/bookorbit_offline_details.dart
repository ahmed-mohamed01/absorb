part of '../api_service.dart';

// Fork-owned: what Cache Library for offline viewing asks BookOrbit for
// (offline_library_cache.dart). A `part` of api_service.dart for the joined
// GETs on the shared client (`_forkGetRaw`), the mapper and the cover URL
// pieces; which slots to fetch is decided outside (`forkOfflineCoverSlots`).
// See FORK_NOTES.md.

extension ForkOfflineDetailsApi on BookOrbitApiService {
  /// A book's detail mapped as `getLibraryItem` maps it, with its cover
  /// frame, for its sheet offline; null when the book is gone (404).
  /// Lighter than `_item`: no progress (the sheet reads the library's), no
  /// narration chapters (they download the whole read-along timing), and
  /// nothing kept in the service's memory (`_forkSetFrame`, not
  /// `_forkWithFrame`, which remembers the item as a sheet seed), so a whole
  /// library passes through without pushing Home's cards out.
  Future<Map<String, dynamic>?> forkOfflineDetail(String bookId) async {
    final Object? detail;
    try {
      detail = await _forkGetRaw('/books/$bookId', null, BookOrbitApiService._timeout);
    } on _BoHttpError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
    if (detail is! Map<String, dynamic>) throw StateError('book $bookId: no detail');
    Map<String, dynamic>? manifest;
    if (BookOrbitApiService._detailHasAudio(detail)) {
      try {
        final m = await _forkGetRaw('/audiobooks/$bookId/manifest', null, BookOrbitApiService._timeout);
        if (m is Map<String, dynamic>) manifest = m;
      } on _BoHttpError catch (e) {
        if (e.status != 404) rethrow;
      }
    }
    return _forkSetFrame(
      BookOrbitMapper.item(detail: detail, manifest: manifest),
      detail['coverAspectRatio'],
    );
  }

  /// The one slot a single-cover book has its cover in, else null.
  String? forkOnlyCoverSlotOf(String? coverVersion) => _forkOnlyCoverSlot(coverVersion);

  /// The slot a book with no frame of its own is asked for in (its
  /// library's cover shape).
  String forkLibraryCoverSlot(String bookId) => _listCoverSlot(bookId);

  /// A grid-size cover URL as `getCoverUrl` builds it for [slot], but with
  /// the cover version given (the one the saved list has, which is what
  /// the offline Library registers) rather than the one in memory.
  /// Thumbnails serve every width up to 400, so the grid, Home and the
  /// sheet share one file.
  String forkThumbnailUrl(String bookId, String slot, String? coverVersion) {
    final t = coverVersion == null ? '' : '&t=${Uri.encodeQueryComponent(coverVersion)}';
    return BookOrbitMediaProxy.instance.urlFor('/api/v1/books/$bookId/thumbnail?medium=$slot$t');
  }

  /// Whether the media proxy is listening, so cover URLs carry the address
  /// the cover cache's keys leave out (`CoverCache.keyFor`).
  Future<bool> forkCoverProxyReady() async {
    await BookOrbitMediaProxy.instance.ensureRunning();
    return BookOrbitMediaProxy.instance.isReady;
  }

  /// One cover's bytes and type, on the shared client: through the media
  /// proxy, which adds a fresh token. Null when the book has no cover: a
  /// 404 or 410, or an answer that is empty or not an image. Anything else
  /// (a timeout, the network, 401, 403, 5xx) throws, so the run tries the
  /// cover again rather than waiting a day.
  Future<({List<int> bytes, String? type})?> forkOfflineCoverBytes(String url) async {
    final viaProxy = BookOrbitMediaProxy.instance.owns(url);
    final r = await (_httpClient ?? forkSharedHttpClient())
        .get(Uri.parse(url), headers: viaProxy ? null : mediaHeaders)
        .timeout(BookOrbitApiService._timeout);
    if (r.statusCode == 404 || r.statusCode == 410) return null;
    if (r.statusCode != 200) throw _BoHttpError(r.statusCode, 'cover');
    final type = r.headers['content-type'];
    if (r.bodyBytes.isEmpty) return null;
    if (type != null && !type.startsWith('image/')) return null;
    return (bytes: r.bodyBytes, type: type);
  }
}
