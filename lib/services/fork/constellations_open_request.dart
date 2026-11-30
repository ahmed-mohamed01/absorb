// Fork-owned: the book page asks the reader it opens to show Constellations
// once the guide arrives, or to jump to a passage picked in the book page's
// Constellations sheet. One request at a time, for one ebook file, kept for
// two minutes. A reader of the same book that opened another file (the
// read-along copy) opens its own sheet instead of jumping, since the passage
// belongs to the other file's guide. See FORK_NOTES.md.
library;

import 'story_guide_model.dart';

const _keepFor = Duration(minutes: 2);

/// A taken request. [jumpTo] is the passage to go to; null opens the sheet.
typedef ConstellationsAsk = ({GuideAnchor? jumpTo});

abstract final class ConstellationsOpenRequest {
  static String? _fileId;
  static String? _bookId;
  static DateTime? _at;
  static GuideAnchor? _jumpTo;

  static void ask(
    String fileId, {
    String? bookId,
    GuideAnchor? jumpTo,
    DateTime? now,
  }) {
    _fileId = fileId;
    _bookId = bookId;
    _jumpTo = jumpTo;
    _at = now ?? DateTime.now();
  }

  /// The reader closed before the guide came: a later open must not pop
  /// the sheet unasked.
  static void clear() {
    _fileId = null;
    _bookId = null;
    _at = null;
    _jumpTo = null;
  }

  /// A reader of [fileId] opened at [openedAt] closed before the guide
  /// came: drop the request it was opened for, so a later open doesn't pop
  /// the sheet unasked. A request asked after it opened is for a newer
  /// reader and stays.
  static void clearFor(
    String fileId, {
    String? bookId,
    required DateTime openedAt,
  }) {
    final at = _at;
    if (!_mine(fileId, bookId) || at == null || at.isAfter(openedAt)) return;
    clear();
  }

  /// The request once for the asked file within two minutes of [ask], else
  /// null; clears the request whatever it answers.
  static ConstellationsAsk? take(
    String fileId, {
    String? bookId,
    DateTime? now,
  }) {
    final mine = _mine(fileId, bookId);
    final sameFile = _fileId == fileId;
    final at = _at;
    final jumpTo = _jumpTo;
    clear();
    if (!mine || at == null) return null;
    if ((now ?? DateTime.now()).difference(at) > _keepFor) return null;
    return (jumpTo: sameFile ? jumpTo : null);
  }

  /// Asked for [fileId], or for another file of [bookId].
  static bool _mine(String fileId, String? bookId) =>
      _fileId != null &&
      (_fileId == fileId || (bookId != null && _bookId == bookId));
}
