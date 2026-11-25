part of '../api_service.dart';

// Fork-owned: the BookOrbit side of `forkReadAlongOnRealTracks`, reached by
// one line in `readAlongTimingsFor` (FORK_NOTES.md).

extension _ForkReadAlongTracks on BookOrbitApiService {
  /// [overlay], the read along in file [fileId] of [bookId], on its audio
  /// files' real lengths, read from that EPUB with the shared client. A
  /// failed read drops the cached timings, so the next open tries again.
  Future<MediaOverlay> _forkRealTracks(
    String bookId,
    int fileId,
    MediaOverlay overlay,
  ) => forkReadAlongOnRealTracks(
    bookId,
    fileId,
    overlay,
    _boUri('/books/files/$fileId/download'),
    mediaHeaders,
    _forkSharedHttpClient,
    forget: () => BookOrbitApiService._readAlongTimings.remove(_key(bookId)),
  );
}
