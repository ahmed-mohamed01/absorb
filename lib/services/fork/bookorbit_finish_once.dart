part of '../api_service.dart';

// Fork-owned: a finish BookOrbit already holds is not sent again. The hook is
// two lines in `_patchProgress`, documented in FORK_NOTES.md.
//
// A finished book's local copy keeps saying finished, so every flush, and a
// player left running at the end while its owner sleeps, sent the finish again:
// the position to the end and the status to read. On a server that had since
// opened an empty read (an Audiobookshelf un-finish, a position bouncing off
// the end), each repeat closed it, and the book gained another finished read.

/// How far through, in percent, BookOrbit's audio position counts as the end.
const forkFinishHeldPercent = 99.5;

extension ForkFinishOnce on BookOrbitApiService {
  /// Whether [bookId] is already finished on the server with its audio at the
  /// end, so a finished push would only repeat it. Any doubt sends the push.
  Future<bool> _forkFinishAlreadyHeld(String bookId) async {
    try {
      final status = ((await _detail(bookId, fresh: true))['readStatus'] as Map?)?['status'];
      // A reread (rereading) still needs its finish; so does a book not yet read.
      if (status != 'read' && status != 'skimmed') return false;
      // An ebook that reads itself aloud has no audiobook position to move.
      if (await _manifest(bookId) == null) return true;
      final percent = ((await _playbackState(bookId))?['percentage'] as num?)?.toDouble();
      return percent != null && percent >= forkFinishHeldPercent;
    } catch (e) {
      debugPrint('[BookOrbit] Finish check for $bookId failed, sending it: $e');
      return false;
    }
  }
}
