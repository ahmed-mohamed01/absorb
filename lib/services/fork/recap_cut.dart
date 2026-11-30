// Fork-owned: the reader's saved place, so the book page can show
// Constellations cut there without opening the reader. Best from the story
// recap reply, where the server places the saved CFI in its own copy of the
// chapter and lists that chapter's quotes before it; servers that predate
// the cut, and offline, cut at the start of the saved chapter instead, which
// shows a little less but never more. See FORK_NOTES.md.
library;

import 'story_guide_cut.dart';

typedef RecapPlace = ({ReaderCut cut, String cfi, double progress});

/// Null when the reply has no position.
RecapPlace? recapPlace(Map<String, dynamic> json) {
  final cut = json['cut'];
  final position = json['position'];
  if (position is! Map) return null;
  final cfi = position['cfi'];
  final chapter = position['chapterIndex'];
  if (cfi is! String || cfi.isEmpty) return null;
  final percentage = position['percentage'];
  final progress = percentage is num
      ? (percentage / 100).clamp(0.0, 1.0).toDouble()
      : 0.0;
  if (cut is Map) {
    final s = cut['s'];
    if (s is! int) return null;
    final quotes = cut['placedQuotes'];
    return (
      // Offsets in the server's copy can't be compared with the guide's, so
      // the chapter goes down the quote path: o only has to be non-null.
      cut: (
        s: s,
        o: 0,
        placedQuotes: {
          if (quotes is List)
            for (final q in quotes)
              if (q is String) q,
        },
        matches: false,
      ),
      cfi: cfi,
      progress: progress,
    );
  }
  if (chapter is! int) return null;
  return (cut: _chapterStart(chapter), cfi: cfi, progress: progress);
}

final _spineStep = RegExp(r'^epubcfi\(/\d+/(\d+)[^!]*!');

/// The saved CFI's chapter, as the server reads it: the spine step N of
/// `epubcfi(/6/N!...)` is item N / 2 - 1.
RecapPlace? cfiPlace(String cfi, double progress) {
  final step = int.tryParse(_spineStep.firstMatch(cfi)?.group(1) ?? '');
  if (step == null || step.isOdd || step < 2) return null;
  return (cut: _chapterStart(step ~/ 2 - 1), cfi: cfi, progress: progress);
}

ReaderCut _chapterStart(int s) =>
    (s: s, o: null, placedQuotes: const <String>{}, matches: false);
