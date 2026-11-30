// Fork-owned: the reader's saved place, so the book page can show
// Constellations cut there without opening the reader. Best from the story
// recap reply, where the server places the saved CFI in its own copy of the
// chapter and lists that chapter's quotes before it; servers that predate
// the cut, and offline, cut at a chapter start instead, which shows a little
// less but never more. A local rewind not yet synced wins over the server.
// See FORK_NOTES.md.
library;

import 'dart:math' as math;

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

/// The reader's spine item for [cfi]: step N of `epubcfi(/6/N!...)` is item
/// N / 2 - 1. Null when the CFI has no spine step.
int? cfiSpineIndex(String? cfi) {
  final step = int.tryParse(_spineStep.firstMatch(cfi ?? '')?.group(1) ?? '');
  if (step == null || step.isOdd || step < 2) return null;
  return step ~/ 2 - 1;
}

/// How far the reader's spine and the guide's sections can drift apart
/// (manifests that add or drop itemrefs), as the reader's own mapping allows.
const _kSpineDrift = 2;

/// The saved CFI's chapter without the book's text to place it: the reader's
/// spine item may sit up to [_kSpineDrift] sections past the guide's, so the
/// cut starts that far back, which shows less but never more.
RecapPlace? cfiPlace(String cfi, double progress) {
  final index = cfiSpineIndex(cfi);
  if (index == null) return null;
  return (
    cut: _chapterStart(math.max(0, index - _kSpineDrift)),
    cfi: cfi,
    progress: progress,
  );
}

/// Where the book page cuts: the server's placed recap, unless the position
/// saved on this device is earlier (a rewind not yet synced), then the
/// earlier one, so the sheet never shows past where the reader is.
RecapPlace? openPlace({
  required RecapPlace? recap,
  required String? savedCfi,
  required double savedProgress,
}) {
  final cfi = savedCfi ?? '';
  if (recap == null) return cfiPlace(cfi, savedProgress);
  final local = cfiSpineIndex(cfi);
  if (local == null || cfi == recap.cfi) return recap;
  final served = cfiSpineIndex(recap.cfi);
  if (served == null) {
    final drifted = cfiPlace(cfi, savedProgress)!;
    return drifted.cut.s < recap.cut.s ? drifted : recap;
  }
  if (local > served || (local == served && savedProgress >= recap.progress)) {
    return recap;
  }
  // Both CFIs share the reader's spine, so the gap carries over to the
  // guide's sections from the server's placed one.
  return (
    cut: _chapterStart(math.max(0, recap.cut.s - (served - local))),
    cfi: cfi,
    progress: savedProgress,
  );
}

ReaderCut _chapterStart(int s) =>
    (s: s, o: null, placedQuotes: const <String>{}, matches: false);
