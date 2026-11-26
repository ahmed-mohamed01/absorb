// Fork-owned: how the Watchlist's Recent and Upcoming views are drawn, chosen
// in their sort sheet (watchlist_sort_sheet.dart) and saved per account.
// See FORK_NOTES.md.

import '../scoped_prefs.dart';

/// The releases as cover tiles or as list rows.
enum WatchlistView { grid, list }

/// Which format's cover a release card shows.
enum WatchlistCover { primary, ebook, audiobook }

/// The format whose cover a card shows for [choice], given the formats it
/// is wanted in: Primary shows the ebook only when the ebook is the only
/// one wanted, and the audiobook otherwise.
String watchlistCoverFormat(WatchlistCover choice, List<String> wanted) =>
    switch (choice) {
      WatchlistCover.ebook => 'ebook',
      WatchlistCover.audiobook => 'audiobook',
      WatchlistCover.primary =>
        wanted.length == 1 && wanted.first == 'ebook' ? 'ebook' : 'audiobook',
    };

/// What one Watchlist card's cover is made of, kept per item so the cover
/// can be picked again whenever [WatchlistViewPrefs.cover] changes.
class WatchlistCoverSource {
  /// The formats the card is wanted in, ebook first.
  final List<String> wanted;

  /// The library book that holds each owned format.
  final Map<String, int> owned;

  /// The work's catalog cover (the book's art) and Audible's audiobook art.
  final String? bookCover, audioCover;

  const WatchlistCoverSource({
    required this.wanted,
    this.owned = const {},
    this.bookCover,
    this.audioCover,
  });

  /// Reads [work] (BookOrbit's `MonitoredWork`) for a card wanted in [wanted].
  factory WatchlistCoverSource.of(
    Map<String, dynamic> work,
    List<String> wanted,
  ) {
    final ids = work['matchedBookIds'];
    String? text(Object? v) => v is String && v.isNotEmpty ? v : null;
    return WatchlistCoverSource(
      wanted: wanted,
      owned: {
        if (ids is Map)
          for (final f in const ['ebook', 'audiobook'])
            if (ids[f] is num) f: (ids[f] as num).toInt(),
      },
      bookCover: text(work['coverUrl']),
      audioCover: text(work['audioCoverUrl']),
    );
  }

  /// The cover to show for [choice].
  /// A format with nothing of its own to show takes the other format's
  /// cover and frame, so the art is never cropped into the wrong shape.
  WatchlistCoverPick pick(WatchlistCover choice) {
    final chosen = watchlistCoverFormat(choice, wanted);
    final other = chosen == 'audiobook' ? 'ebook' : 'audiobook';
    final format = _has(chosen) || !_has(other) ? chosen : other;
    return WatchlistCoverPick(format, owned[format], _art(format));
  }

  String? _art(String format) => format == 'audiobook' ? audioCover : bookCover;

  bool _has(String format) => owned[format] != null || _art(format) != null;
}

/// A card's cover: drawn in [format]'s frame, from the library book that owns
/// that format when there is one ([ownedBookId]), else from [url], the
/// work's art for that format.
class WatchlistCoverPick {
  final String format;
  final int? ownedBookId;
  final String? url;

  const WatchlistCoverPick(this.format, this.ownedBookId, this.url);

  /// Width over height: square for an audiobook, 2:3 for an ebook.
  double get frame => format == 'audiobook' ? 1.0 : 2 / 3;

  /// The cover slot of the owned book to ask for.
  String get slot => format == 'audiobook' ? 'audio' : 'ebook';
}

/// The saved [WatchlistView] and [WatchlistCover], read at start-up by
/// `ForkSettings.load`.
class WatchlistViewPrefs {
  WatchlistViewPrefs._();

  static const _viewKey = 'fork_watchlist_view';
  static const _coverKey = 'fork_watchlist_cover';

  static WatchlistView view = WatchlistView.grid;
  static WatchlistCover cover = WatchlistCover.primary;

  static Future<void> load() async {
    view =
        _parse(WatchlistView.values, await ScopedPrefs.getString(_viewKey)) ??
        WatchlistView.grid;
    cover =
        _parse(WatchlistCover.values, await ScopedPrefs.getString(_coverKey)) ??
        WatchlistCover.primary;
  }

  static Future<void> setView(WatchlistView value) async {
    view = value;
    await ScopedPrefs.setString(_viewKey, value.name);
  }

  static Future<void> setCover(WatchlistCover value) async {
    cover = value;
    await ScopedPrefs.setString(_coverKey, value.name);
  }

  static T? _parse<T extends Enum>(List<T> values, String? name) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return null;
  }
}
