// Fork-owned: the Library's count in books when series are collapsed. Pure
// Dart, so it is unit-tested on its own. See FORK_NOTES.md.
//
// With Collapse Series on, the server counts tiles: a series is one, however
// many books it holds. Upstream's "931/931 books" was that tile count, for a
// library of about 1800 books.

// The Library screen reaches the offline sort through this import.
export 'library_snapshot.dart' show ForkLibrarySnapshot;
export 'offline_library_sort.dart';

/// The books behind a collapsed page's tiles: a series tile counts its books,
/// anything else counts once.
int forkBooksBehind(Iterable<Map<String, dynamic>> items) {
  var books = 0;
  for (final item in items) {
    final collapsed = item['collapsedSeries'];
    final count = collapsed is Map ? collapsed['numBooks'] : null;
    books += count is int && count > 0 ? count : 1;
  }
  return books;
}

/// What the count shows with series collapsed, or null to keep upstream's
/// text: before the server has said how many books there are, and when no
/// series is folded and the tile count is already the book count.
///
/// [bookTotal] is the server's count of books for the listing, when known.
/// A listing with no more pages to load is counted from its own tiles.
({int loaded, int total})? forkCollapsedBookCount({
  required int? bookTotal,
  required int tileTotal,
  required int loadedBooks,
  required bool hasMore,
}) {
  final total = bookTotal ?? (hasMore ? null : loadedBooks);
  if (total == null || total <= tileTotal) return null;
  return (loaded: loadedBooks > total ? total : loadedBooks, total: total);
}

/// The book totals the server has given, by listing. Kept while the Library
/// screen lives, so a listing opened again shows its count straight away.
class ForkBookTotals {
  final _totals = <String, int>{};

  int _stamp = -1;
  int _length = -1;
  int _books = 0;

  int? operator [](String listing) => _totals[listing];

  /// [forkBooksBehind] for the screen's own list, counted again only after a
  /// load ([stamp] moves on each one) or a change of length. The count is
  /// read on every build of the Library header.
  int loadedBooks(List<Map<String, dynamic>> items, int stamp) {
    if (stamp != _stamp || items.length != _length) {
      _stamp = stamp;
      _length = items.length;
      _books = forkBooksBehind(items);
    }
    return _books;
  }

  /// Asks [load] for [listing]'s total and keeps it. A failed ask (null)
  /// keeps the last answer. True when the kept total changed.
  Future<bool> refresh(String listing, Future<int?> Function() load) async {
    final total = await load();
    if (total == null || _totals[listing] == total) return false;
    _totals[listing] = total;
    return true;
  }
}
