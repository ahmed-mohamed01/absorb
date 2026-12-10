// Fork-owned, pure Dart: the decisions behind Cache Library for offline
// viewing (offline_library_cache.dart): which books to fetch again, which
// ids may name a file, whether the download may run, how it is paced, and
// the setting's progress line. See FORK_NOTES.md.

/// What the server's list says of one book, kept small: the run holds one per
/// book of the account, never the book itself.
class ForkCacheWant {
  final String id;
  final int? updatedAt;
  final String? coverVersion;
  final double? frame;
  final bool hasCover;

  const ForkCacheWant({
    required this.id,
    this.updatedAt,
    this.coverVersion,
    this.frame,
    this.hasCover = false,
  });

  /// From a saved list entry (`items_<library>.json`); null for anything
  /// that isn't a book with a usable id.
  static ForkCacheWant? fromListItem(Object? item) {
    if (item is! Map) return null;
    final id = item['id'];
    if (id is! String || !forkSafeCacheId(id)) return null;
    final media = item['media'];
    if (media is! Map) return null;
    final bo = item['bookOrbit'];
    final cv = bo is Map ? bo['coverVersion'] : null;
    final frame = media['coverAspectRatio'];
    final cover = media['coverPath'];
    final ts = item['updatedAt'];
    return ForkCacheWant(
      id: id,
      updatedAt: ts is num ? ts.toInt() : null,
      coverVersion: cv is String ? cv : null,
      frame: frame is num ? frame.toDouble() : null,
      hasCover: cover is String && cover.isNotEmpty,
    );
  }
}

/// What was saved for one book: the list's `updatedAt` and cover version
/// it was saved at, the bytes its detail file and the covers this feature
/// downloaded take, and those covers' cache keys (only they are removed when
/// the setting goes off; a cover the app had cached already stays).
class ForkCacheEntry {
  final int? updatedAt;
  final String? coverVersion;
  final int detailBytes;
  final int coverBytes;
  final List<String> covers;

  const ForkCacheEntry({
    this.updatedAt,
    this.coverVersion,
    this.detailBytes = 0,
    this.coverBytes = 0,
    this.covers = const [],
  });

  int get bytes => detailBytes + coverBytes;

  List<Object?> toJson() => [
    updatedAt,
    coverVersion,
    detailBytes,
    covers,
    coverBytes,
  ];

  static ForkCacheEntry? fromJson(Object? raw) {
    if (raw is! List || raw.length < 5) return null;
    int count(Object? v) => v is num ? v.toInt() : 0;
    final u = raw[0];
    final cv = raw[1];
    final c = raw[3];
    return ForkCacheEntry(
      updatedAt: u is num ? u.toInt() : null,
      coverVersion: cv is String ? cv : null,
      detailBytes: count(raw[2]),
      coverBytes: count(raw[4]),
      covers: c is List
          ? [
              for (final k in c)
                if (k is String) k,
            ]
          : const [],
    );
  }
}

/// A short list (under half the trusted total) and when that same count
/// was first seen; see [forkOfflineCacheDiff].
typedef ForkShortList = ({int count, int since});

/// How often a book has failed in a row and when it last did.
typedef ForkBookFail = ({int at, int count});

/// The saved books of one account, with the size of the server's list at
/// the last run, the list size removals are judged against ([trustedTotal])
/// and a short list waiting to be trusted ([short]), when covers were last
/// checked against the cache, when each cover that could not be fetched
/// last failed (by cover cache key), and the books that failed lately.
class ForkCacheIndex {
  static const int version = 1;

  final Map<String, ForkCacheEntry> items;
  final Map<String, int> coverFails;
  final Map<String, ForkBookFail> bookFails;
  int total;
  int trustedTotal;
  ForkShortList? short;
  int coversCheckedAt;

  ForkCacheIndex({
    Map<String, ForkCacheEntry>? items,
    Map<String, int>? coverFails,
    Map<String, ForkBookFail>? bookFails,
    this.total = 0,
    int? trustedTotal,
    this.short,
    this.coversCheckedAt = 0,
  }) : items = items ?? {},
       coverFails = coverFails ?? {},
       bookFails = bookFails ?? {},
       trustedTotal = trustedTotal ?? total;

  /// [id] failed at [now]: one more in its row of failures.
  void noteBookFail(String id, int now) =>
      bookFails[id] = (at: now, count: (bookFails[id]?.count ?? 0) + 1);

  int get bytes => items.values.fold(0, (sum, e) => sum + e.bytes);

  /// Forgets failures old enough to be tried again, so the map holds only
  /// covers waiting out their pause.
  void pruneCoverFails(int now) =>
      coverFails.removeWhere((_, at) => forkCoverRetryDue(at, now));

  Map<String, Object?> toJson() => {
    'v': version,
    'total': total,
    'coversCheckedAt': coversCheckedAt,
    'coverFails': coverFails,
    'trustedTotal': trustedTotal,
    if (short case final s?) 'short': [s.count, s.since],
    'bookFails': {
      for (final f in bookFails.entries) f.key: [f.value.at, f.value.count],
    },
    'items': {for (final e in items.entries) e.key: e.value.toJson()},
  };

  /// Null for another version or anything unreadable; ids that could not
  /// name a file are dropped.
  static ForkCacheIndex? fromJson(Object? raw) {
    if (raw is! Map || raw['v'] != version) return null;
    final items = raw['items'];
    if (items is! Map) return null;
    final out = <String, ForkCacheEntry>{};
    for (final e in items.entries) {
      final id = e.key;
      final entry = ForkCacheEntry.fromJson(e.value);
      if (id is String && forkSafeCacheId(id) && entry != null) out[id] = entry;
    }
    final total = raw['total'];
    final checked = raw['coversCheckedAt'];
    final fails = raw['coverFails'];
    final trusted = raw['trustedTotal'];
    final short = raw['short'];
    final books = raw['bookFails'];
    return ForkCacheIndex(
      items: out,
      coverFails: {
        if (fails is Map)
          for (final f in fails.entries)
            if (f.key is String && f.value is num)
              f.key as String: (f.value as num).toInt(),
      },
      bookFails: {
        if (books is Map)
          for (final f in books.entries)
            if (f.key is String &&
                forkSafeCacheId(f.key as String) &&
                f.value is List &&
                (f.value as List).length == 2 &&
                (f.value as List).every((v) => v is num))
              f.key as String: (
                at: ((f.value as List)[0] as num).toInt(),
                count: ((f.value as List)[1] as num).toInt(),
              ),
      },
      total: total is num ? total.toInt() : out.length,
      trustedTotal: trusted is num ? trusted.toInt() : null,
      short: short is List && short.length == 2 && short.every((v) => v is num)
          ? (count: (short[0] as num).toInt(), since: (short[1] as num).toInt())
          : null,
      coversCheckedAt: checked is num ? checked.toInt() : 0,
    );
  }
}

/// Whether [id] may name a file: server ids are untrusted, so only plain
/// letters, digits, `_` and `-`, at most 64 of them. Anything else is not
/// cached (rather than rewritten, so two ids can never share a file).
bool forkSafeCacheId(String id) => _safeId.hasMatch(id);
final _safeId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

/// How long a list under half the trusted total must keep the same count
/// before its removals are trusted.
const forkShortListTrustedAfter = Duration(hours: 6);

/// The books to fetch (new, or their `updatedAt` or cover version moved
/// since saved) and to remove (saved but gone from the server). Removal
/// only when [complete]: every library's list was read, so a list that
/// failed to load never deletes its books. An empty list never removes
/// anything. A list under half of [previousTotal] (the last trusted total)
/// is [held] until runs at least [forkShortListTrustedAfter] apart saw the
/// same count: [short] is that count and when it was first seen, from the
/// last run, and the answer's `short` and `trustedTotal` are what the next
/// run is given. A server answering short by mistake doesn't wipe the saved
/// library, however often the app starts meanwhile.
({
  List<String> fetch,
  List<String> remove,
  bool held,
  ForkShortList? short,
  int trustedTotal,
})
forkOfflineCacheDiff(
  Iterable<ForkCacheWant> server,
  Map<String, ForkCacheEntry> saved, {
  required bool complete,
  int previousTotal = 0,
  ForkShortList? short,
  int now = 0,
}) {
  final fetch = <String>[];
  final seen = <String>{};
  for (final w in server) {
    if (!forkSafeCacheId(w.id) || !seen.add(w.id)) continue;
    final s = saved[w.id];
    if (s == null ||
        s.updatedAt != w.updatedAt ||
        s.coverVersion != w.coverVersion) {
      fetch.add(w.id);
    }
  }
  final gone = [
    for (final id in saved.keys)
      if (!seen.contains(id)) id,
  ];
  final n = seen.length;
  if (!complete) {
    // A partial list says nothing about the library's size.
    return (
      fetch: fetch,
      remove: <String>[],
      held: false,
      short: short,
      trustedTotal: n > previousTotal ? n : previousTotal,
    );
  }
  if (n == 0) {
    return (
      fetch: fetch,
      remove: <String>[],
      held: gone.isNotEmpty,
      short: short,
      trustedTotal: previousTotal,
    );
  }
  if (n * 2 >= previousTotal) {
    return (
      fetch: fetch,
      remove: gone,
      held: false,
      short: null,
      trustedTotal: n,
    );
  }
  final same = short != null && short.count == n;
  if (same && now - short.since >= forkShortListTrustedAfter.inMilliseconds) {
    return (
      fetch: fetch,
      remove: gone,
      held: false,
      short: null,
      trustedTotal: n,
    );
  }
  return (
    fetch: fetch,
    remove: <String>[],
    held: gone.isNotEmpty,
    short: same ? short : (count: n, since: now),
    trustedTotal: previousTotal,
  );
}

/// How long a book that failed [count] times in a row waits before it is
/// asked for again: not at all after one failure (the next run retries it,
/// after the others), then an hour, doubling up to two days.
Duration forkBookRetryWait(int count) {
  if (count <= 1) return Duration.zero;
  final hours = 1 << (count - 2).clamp(0, 6);
  return Duration(hours: hours > 48 ? 48 : hours);
}

/// Whether a book that failed as [fail] says (null: never) may be asked
/// for again at [now].
bool forkBookRetryDue(ForkBookFail? fail, int now) =>
    fail == null ||
    now - fail.at >= forkBookRetryWait(fail.count).inMilliseconds;

/// The run's work in order: books that failed lately and still wait out
/// their pause are left out, those due again go after every other book, so
/// a few books that always fail never stop the rest. Repeats are dropped.
List<String> forkOrderCacheWork(
  Iterable<String> work,
  Map<String, ForkBookFail> fails,
  int now,
) {
  final fresh = <String>[];
  final retry = <String>[];
  final seen = <String>{};
  for (final id in work) {
    if (!seen.add(id)) continue;
    final f = fails[id];
    if (f == null) {
      fresh.add(id);
    } else if (forkBookRetryDue(f, now)) {
      retry.add(id);
    }
  }
  return [...fresh, ...retry];
}

/// Whether a JSON value encodes to more than about [limit] bytes, found
/// without encoding it: strings and keys count their length, and the walk
/// stops as soon as the limit is passed, so a big value costs no more than
/// [limit]'s worth of counting.
bool forkJsonLooksBig(Object? value, int limit) {
  var size = 0;
  final stack = <Object?>[value];
  while (stack.isNotEmpty) {
    final v = stack.removeLast();
    if (v is String) {
      size += v.length + 2;
    } else if (v is Map) {
      size += 2;
      for (final e in v.entries) {
        size += e.key.toString().length + 4;
        if (size > limit) return true;
        stack.add(e.value);
      }
    } else if (v is List) {
      size += 2;
      for (final e in v) {
        if (++size > limit) return true;
        stack.add(e);
      }
    } else {
      size += 8;
    }
    if (size > limit) return true;
  }
  return false;
}

/// How long a cover the server has none of (gone, empty, not an image)
/// waits before it is asked for again.
const forkCoverRetryEvery = Duration(days: 1);

/// Whether a cover that last failed at [failedAt] (null: never) may be
/// asked for again at [now].
bool forkCoverRetryDue(int? failedAt, int now) =>
    failedAt == null || now - failedAt > forkCoverRetryEvery.inMilliseconds;

/// The cover slots to cache for a book, so every place that shows it finds
/// its cover: the one slot a single-cover book has ([onlySlot]) is the only
/// one any request names; a book with [both] covers may show either (the
/// grid by tile shape, the sheet both at once); otherwise the slot its own
/// [frame] picks, as the grid and the sheet ask, or its library's.
List<String> forkOfflineCoverSlots({
  String? onlySlot,
  required bool both,
  double? frame,
  required String Function() listSlot,
}) {
  if (onlySlot != null) return [onlySlot];
  if (both) return const ['audio', 'ebook'];
  if (frame != null) return [frame >= 0.99 ? 'audio' : 'ebook'];
  return [listSlot()];
}

/// Whether the connection is Wi-Fi (or a cable): what `connectivity_plus`
/// reports, by name. A VPN over Wi-Fi reports both; cellular alone, or a
/// VPN with nothing under it, is not Wi-Fi.
bool forkOnWifi(Iterable<String> kinds) =>
    kinds.contains('wifi') || kinds.contains('ethernet');

/// Why the bulk download may not run now, or null when it may.
String? forkOfflineCacheBlocked({
  required bool settingOn,
  required bool bookOrbitPhone,
  required bool offline,
  required bool wifi,
  required bool foreground,
}) {
  if (!settingOn) return 'off';
  if (!bookOrbitPhone) return 'not BookOrbit';
  if (offline) return 'offline';
  if (!wifi) return 'no Wi-Fi';
  if (!foreground) return 'in the background';
  return null;
}

/// Whether a run may write its index (the books and covers it fetched). Not
/// tied to being online: a run that stopped because the connection went
/// still writes what it got, or its books are fetched again and its covers
/// lose their owner. The store is the account's own folder, so the run
/// (not stopped by a turn-off or an account load), the account and the
/// setting are what count.
bool forkOfflineCacheMayWrite({
  required bool sameRun,
  required bool sameScope,
  required bool settingOn,
}) => sameRun && sameScope && settingOn;

/// The covers fetched this run that the index just written does not list
/// (a book stopped between storing a cover and its entry, the run having
/// gone offline): still the feature's, so a turn-off drops them, and the
/// next run that finds them in the cover cache lists them.
Set<String> forkCoversStillUnflushed(
  Set<String> unflushed,
  Iterable<ForkCacheEntry> indexed,
) {
  final listed = {for (final e in indexed) ...e.covers};
  return {
    for (final k in unflushed)
      if (!listed.contains(k)) k,
  };
}

/// The cover cache's file cap before Cache Library for offline viewing, and
/// while it is off (Audiobookshelf included).
const forkCoverCacheBase = 3000;

/// The cover cache's file cap: [forkCoverCacheBase], plus while the setting
/// is on room for both covers of every saved book, so the covers the feature
/// relies on are never pushed out by browsing (and then fetched again by
/// the daily check, round after round).
int forkCoverCacheCapacity({required bool on, required int books}) =>
    on ? forkCoverCacheBase + 2 * (books < 0 ? 0 : books) : forkCoverCacheBase;

/// Runs one [body] at a time: a call while one runs gets that one's future,
/// set before the body's first await, so overlapping starts never both run
/// and a waiter always sees the run in flight.
class ForkSingleFlight {
  Future<void>? _current;

  /// The run in flight, or null.
  Future<void>? get current => _current;

  Future<void> run(Future<void> Function() body) {
    final running = _current;
    if (running != null) return running;
    late final Future<void> mine;
    mine = body().whenComplete(() {
      // Only this run's own future is cleared.
      if (identical(_current, mine)) _current = null;
    });
    _current = mine;
    return mine;
  }
}

/// How a run ended.
enum ForkBatchEnd { done, stopped, failing }

/// Runs [work] [width] at a time (clamped to 1 to 3, so the server is never
/// asked for more at once), waiting [pause] between batches. [keepGoing] is
/// asked before each batch; [run] answers whether the item went through.
/// [maxFailuresInRow] failed items in a row (the server or the network in
/// trouble) end the run with [ForkBatchEnd.failing].
Future<({int done, ForkBatchEnd end})> forkRunInBatches<T>(
  List<T> work, {
  required Future<bool> Function(T) run,
  required bool Function() keepGoing,
  int width = 3,
  Duration pause = const Duration(seconds: 1),
  int maxFailuresInRow = 6,
  Future<void> Function(Duration)? wait,
  void Function(int done)? onBatch,
}) async {
  final step = width.clamp(1, 3);
  final sleep = wait ?? (d) => Future<void>.delayed(d);
  var done = 0;
  var failuresInRow = 0;
  for (var i = 0; i < work.length; i += step) {
    if (!keepGoing()) return (done: done, end: ForkBatchEnd.stopped);
    if (i > 0) {
      await sleep(pause);
      if (!keepGoing()) return (done: done, end: ForkBatchEnd.stopped);
    }
    final batch = work.sublist(i, (i + step).clamp(0, work.length));
    final results = await Future.wait(
      batch.map((t) async {
        try {
          return await run(t);
        } catch (_) {
          return false;
        }
      }),
    );
    for (final ok in results) {
      if (ok) {
        done++;
        failuresInRow = 0;
      } else {
        failuresInRow++;
      }
    }
    onBatch?.call(done);
    if (failuresInRow >= maxFailuresInRow) {
      return (done: done, end: ForkBatchEnd.failing);
    }
  }
  return (done: done, end: ForkBatchEnd.done);
}

/// [n] with thousands separated by commas.
String forkGroupThousands(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// [bytes] as a short size: KB under a megabyte, whole MB under ten
/// gigabytes' worth, else GB with one decimal.
String forkShortSize(int bytes) {
  const mb = 1024 * 1024;
  if (bytes < mb) return '${(bytes / 1024).ceil()} KB';
  if (bytes < 1024 * mb)
    return '${forkGroupThousands((bytes / mb).round())} MB';
  return '${(bytes / (1024 * mb)).toStringAsFixed(1)} GB';
}

/// What the download is doing.
enum ForkCachePhase { idle, waitingForWifi, running, removing }

/// The setting's subtitle: what it does when off; when on, that it uses
/// Wi-Fi only, then how far it got and the size once known
/// ("1,200 of 1,839 books, 48 MB").
String forkOfflineCacheSummary({
  required bool on,
  required ForkCachePhase phase,
  int done = 0,
  int total = 0,
  int bytes = 0,
}) {
  if (phase == ForkCachePhase.removing) return 'Removing the saved library';
  if (!on) {
    return "Saves every book's details and cover, so the Library and book "
        'pages open offline. Wi-Fi only';
  }
  final parts = <String>[
    phase == ForkCachePhase.waitingForWifi ? 'Waiting for Wi-Fi' : 'Wi-Fi only',
  ];
  if (total > 0) {
    final shown = done > total ? total : done;
    parts.add(
      shown >= total
          ? '${forkGroupThousands(total)} books'
          : '${forkGroupThousands(shown)} of ${forkGroupThousands(total)} books',
    );
  }
  if (bytes > 0) parts.add(forkShortSize(bytes));
  final text = parts.join(', ');
  return phase == ForkCachePhase.running && total > 0 && done < total
      ? '$text, saving'
      : text;
}

/// A book's sheet detail fetched online, as the bulk download saves it: the
/// reading progress dropped (the sheet reads the library's, and a saved one
/// goes stale), or null for an item that isn't a book this feature saves.
/// Narration chapters the sheet already has stay: they are only a chapter
/// list, which the saved sheet shows as the live one does.
Map<String, dynamic>? forkOfferedDetail(Map<String, dynamic> item) {
  final id = item['id'];
  if (id is! String || !forkSafeCacheId(id) || item['media'] is! Map) {
    return null;
  }
  return {...item}..remove('userMediaProgress');
}

/// The index entry for a detail the sheet offered ([want], read off the
/// detail itself), [detailBytes] long. Covers stay as [old] has them: the
/// sheet fetches none, and a turn-off still drops the ones this feature
/// downloaded. A book saved for the first time that has a cover gets no
/// cover version, so the next run fetches it once and its covers with it
/// (rather than waiting for the daily cover check); one without a cover
/// is done. A cover version that moved keeps the old one, so the next run
/// fetches the book again, new covers included; an `updatedAt` the list
/// doesn't share likewise makes the run fetch it once more.
ForkCacheEntry forkOfferedEntry(
  ForkCacheEntry? old,
  ForkCacheWant want,
  int detailBytes,
) => ForkCacheEntry(
  updatedAt: want.updatedAt,
  coverVersion: old == null
      ? (want.hasCover ? null : want.coverVersion)
      : old.coverVersion == want.coverVersion
      ? want.coverVersion
      : old.coverVersion,
  detailBytes: detailBytes,
  coverBytes: old?.coverBytes ?? 0,
  covers: old?.covers ?? const [],
);

/// Whether an offer would change nothing in [old]'s entry, so neither the
/// detail nor the index is written again (a sheet reloads after actions,
/// polls and file changes). The caller also checks the detail file exists.
bool forkOfferUnchanged(ForkCacheEntry? old, ForkCacheWant want) {
  if (old == null) return false;
  final next = forkOfferedEntry(old, want, 0);
  return next.updatedAt == old.updatedAt &&
      next.coverVersion == old.coverVersion;
}
