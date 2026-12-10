// Fork-owned: Cache Library for offline viewing (Fork settings). On a
// BookOrbit phone with the setting on, every book of every library of the
// account gets its detail (as its sheet shows it) and a grid-size cover saved,
// so the Library and book pages open offline and when the server can't be
// reached. Wi-Fi only, in the background once Home has loaded and the app has
// been idle, three requests at a time at most with a pause between batches.
// It resumes where it stopped and afterwards fetches only books whose
// `updatedAt` or cover changed, and removes books gone from the server.
// A book's sheet opened online, on any network, also saves the detail it
// fetched (`offerDetail`), so books looked at show offline before a run
// reaches them; covers stay the runs' (Wi-Fi only).
// Pure decisions: offline_library_cache_model.dart; files:
// offline_library_cache_store.dart. See FORK_NOTES.md.
import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api_service.dart';
import '../scoped_prefs.dart';
import 'cover_cache.dart';
import 'cover_frame.dart';
import 'fork_settings.dart';
import 'library_snapshot.dart';
import 'offline_library_cache_model.dart';
import 'offline_library_cache_store.dart';

/// What the library provider lends one run: the account it is for, and a
/// way to tell that the account load, the scope and the connection are still
/// the ones the run started with.
class ForkOfflineCacheHost {
  final String scope;
  final BookOrbitApiService api;

  /// Same account load and scope, online, still BookOrbit.
  final bool Function() isCurrent;

  /// The account's real book libraries (no Dashboard, Book Dock, Watchlist
  /// or podcasts).
  final List<String> Function() libraryIds;

  /// A library's saved item list, brought up to date first when it is
  /// stale (the library snapshot's own refresh); null when it can't be had.
  final Future<List<dynamic>?> Function(String libraryId) listOf;

  const ForkOfflineCacheHost({
    required this.scope,
    required this.api,
    required this.isCurrent,
    required this.libraryIds,
    required this.listOf,
  });
}

/// The download's state, for the setting's subtitle.
@immutable
class ForkOfflineCacheStatus {
  final ForkCachePhase phase;
  final int done;
  final int total;
  final int bytes;

  const ForkOfflineCacheStatus({
    this.phase = ForkCachePhase.idle,
    this.done = 0,
    this.total = 0,
    this.bytes = 0,
  });

  ForkOfflineCacheStatus copyWith({
    ForkCachePhase? phase,
    int? done,
    int? total,
    int? bytes,
  }) => ForkOfflineCacheStatus(
    phase: phase ?? this.phase,
    done: done ?? this.done,
    total: total ?? this.total,
    bytes: bytes ?? this.bytes,
  );

  @override
  bool operator ==(Object other) =>
      other is ForkOfflineCacheStatus &&
      other.phase == phase &&
      other.done == done &&
      other.total == total &&
      other.bytes == bytes;

  @override
  int get hashCode => Object.hash(phase, done, total, bytes);
}

class ForkOfflineLibraryCache {
  ForkOfflineLibraryCache._();
  static final ForkOfflineLibraryCache instance = ForkOfflineLibraryCache._();

  /// How long after the last Home load the download waits, so it never
  /// competes with a start or a refresh.
  static const idleDelay = Duration(seconds: 10);

  /// Requests at once, and the pause between batches.
  static const width = 3;
  static const pause = Duration(milliseconds: 1500);

  /// Covers are checked against the cover cache (which drops files unseen
  /// for 60 days) at most this often.
  static const coverCheckEvery = Duration(days: 1);

  /// The index is written every this many books, so a kill loses little.
  static const _flushEvery = 30;

  /// A progress line is logged every this many books.
  static const _logEvery = 100;

  /// The account's progress line, kept per account so the setting shows it
  /// at once.
  static const _summaryKey = 'forkCacheLibraryOfflineSummary';

  final ValueNotifier<ForkOfflineCacheStatus> status = ValueNotifier(
    const ForkOfflineCacheStatus(),
  );

  ForkOfflineCacheHost? _host;
  Timer? _timer;

  /// Covers this feature put in the cover cache, by account scope, that the
  /// index on disk may not list yet (fetched since its last write). Added
  /// before each cover is stored, so turning off mid-run removes them too.
  final Map<String, Set<String>> _unflushedCovers = {};

  /// The start in flight, from its first line (the gate's awaits included),
  /// so two starts never both run and a turn-off always waits for it.
  final _runs = ForkSingleFlight();
  Future<void>? get _running => _runs.current;

  /// Whether the phone is on Wi-Fi; tests set their own.
  @visibleForTesting
  static Future<bool> Function()? wifiCheck;

  /// Starts a run for [host] now, as the idle timer would.
  @visibleForTesting
  Future<void> startNow(ForkOfflineCacheHost host) {
    _host = host;
    return _start();
  }

  /// Bumped to stop the run in flight.
  int _runGen = 0;
  bool _wifi = false;
  StreamSubscription<List<ConnectivityResult>>? _connectivity;
  AppLifecycleListener? _lifecycle;

  bool get _foreground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  /// The saved progress line of the signed-in account (from `ForkSettings.load`,
  /// after the setting), which also sizes the cover cache for its books.
  Future<void> loadSummary() async {
    final raw = await ScopedPrefs.getString(_summaryKey);
    final parts = (raw ?? '').split(',').map(int.tryParse).toList();
    status.value = parts.length == 3 && !parts.contains(null)
        ? ForkOfflineCacheStatus(
            done: parts[0]!,
            total: parts[1]!,
            bytes: parts[2]!,
          )
        : const ForkOfflineCacheStatus();
    _sizeCoverCache(status.value.done);
  }

  /// The cover cache keeps room for this account's saved covers while the
  /// setting is on, and its old cap otherwise.
  static void _sizeCoverCache(int books) =>
      CoverCache.capacity = forkCoverCacheCapacity(
        on: ForkSettings.cacheLibraryOffline,
        books: books,
      );

  /// A Home load finished (or the setting was turned on): the download
  /// starts [after] that, unless another load comes first.
  void schedule(ForkOfflineCacheHost host, {Duration after = idleDelay}) {
    _host = host;
    if (!ForkSettings.cacheLibraryOffline) return;
    _watch();
    _timer?.cancel();
    _timer = Timer(after, () => unawaited(_start()));
  }

  /// Stops the run (it finishes the requests in flight, writes nothing
  /// after) and deletes everything it saved for [scope], covers it fetched
  /// included. Covers the app had cached on its own stay.
  Future<void> turnOff(String scope) {
    late final Future<void> mine;
    mine = _turnOff(scope).whenComplete(() {
      // A later turn-off's removal stays waited for.
      if (identical(_removing, mine)) _removing = null;
    });
    return _removing = mine;
  }

  /// The removal under way; a run turned on meanwhile waits for it.
  Future<void>? _removing;

  Future<void> _turnOff(String scope) async {
    _timer?.cancel();
    _runGen++;
    _unwatch();
    // The status line is the signed-in account's: another account's removal
    // (the page was left mid-switch) leaves it alone.
    bool shown() => ForkLibrarySnapshot.currentScope == scope;
    if (shown()) {
      status.value = status.value.copyWith(phase: ForkCachePhase.removing);
    }
    try {
      // A run that ended in an error has nothing more to write: its error
      // was logged by `_start`, and the removal goes on.
      try {
        await _running;
      } catch (_) {}
      await _flushing;
      // A detail a sheet offered is written before the folder goes.
      await _offering;
      final store = ForkOfflineDetailStore.inScopeFolder(
        await ForkLibrarySnapshot.folderFor(scope),
      );
      final covers = {
        ...await store.deleteAll(),
        ...?_unflushedCovers.remove(scope),
      };
      for (final k in covers) {
        try {
          await CoverCache.instance.removeFile(k);
        } catch (_) {}
      }
      debugPrint('[OfflineCache] removed, ${covers.length} covers dropped');
    } catch (e) {
      debugPrint('[OfflineCache] remove failed: $e');
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(ScopedPrefs.keyForScope(scope, _summaryKey));
    } catch (e) {
      debugPrint('[OfflineCache] summary not removed: $e');
    }
    if (shown()) {
      status.value = const ForkOfflineCacheStatus();
      _sizeCoverCache(0);
    }
  }

  /// The account changed or signed out: whatever runs stops.
  void cancel() {
    _timer?.cancel();
    _runGen++;
    _host = null;
    _unwatch();
  }

  void _watch() {
    _lifecycle ??= AppLifecycleListener(
      onResume: () {
        final host = _host;
        if (host != null) schedule(host);
      },
    );
    _connectivity ??= Connectivity().onConnectivityChanged.listen((kinds) {
      final was = _wifi;
      _wifi = forkOnWifi(kinds.map((k) => k.name));
      final host = _host;
      if (_wifi && !was && host != null) schedule(host);
    });
  }

  void _unwatch() {
    unawaited(_connectivity?.cancel());
    _connectivity = null;
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  Future<void> _start() => _runs.run(() async {
    try {
      await _startRun();
    } catch (e) {
      debugPrint('[OfflineCache] start failed: $e');
    }
  });

  Future<bool> _checkWifi() async =>
      forkOnWifi((await Connectivity().checkConnectivity()).map((k) => k.name));

  Future<void> _startRun() async {
    await _removing;
    final host = _host;
    if (host == null) return;
    try {
      _wifi = await (wifiCheck ?? _checkWifi)();
    } catch (_) {
      _wifi = false;
    }
    final blocked = forkOfflineCacheBlocked(
      settingOn: ForkSettings.cacheLibraryOffline,
      bookOrbitPhone: true,
      offline: !host.isCurrent(),
      wifi: _wifi,
      foreground: _foreground,
    );
    if (blocked != null) {
      if (blocked == 'no Wi-Fi') {
        status.value = status.value.copyWith(
          phase: ForkCachePhase.waitingForWifi,
        );
      }
      debugPrint('[OfflineCache] not now: $blocked');
      return;
    }
    try {
      await _run(host);
    } catch (e) {
      debugPrint('[OfflineCache] run failed: $e');
    } finally {
      if (status.value.phase == ForkCachePhase.running) {
        status.value = status.value.copyWith(
          phase: _wifi ? ForkCachePhase.idle : ForkCachePhase.waitingForWifi,
        );
      }
    }
    // A Home load for another account came in while this one ran.
    final next = _host;
    if (next != null && !identical(next, host) && next.isCurrent()) {
      schedule(next);
    }
  }

  /// The index of the run in flight, for details sheets offer meanwhile,
  /// so the run's own index writes never drop them.
  _ForkLiveIndex? _live;

  Future<void> _run(ForkOfflineCacheHost host) async {
    // Offers made before this point are on disk before the index is read;
    // later ones go into the run's index.
    final live = _ForkLiveIndex(host.scope);
    final offers = _offering;
    _live = live;
    try {
      await _runWith(host, live, offers);
    } finally {
      if (!live.ready.isCompleted) live.ready.complete(null);
      if (identical(_live, live)) _live = null;
    }
  }

  Future<void> _runWith(
    ForkOfflineCacheHost host,
    _ForkLiveIndex live,
    Future<void> offers,
  ) async {
    final gen = ++_runGen;
    bool keepGoing() =>
        gen == _runGen &&
        ForkSettings.cacheLibraryOffline &&
        _wifi &&
        _foreground &&
        host.isCurrent();
    // Writes don't need the connection (see `forkOfflineCacheMayWrite`).
    bool mayWrite() => forkOfflineCacheMayWrite(
      sameRun: gen == _runGen,
      sameScope: ForkLibrarySnapshot.currentScope == host.scope,
      settingOn: ForkSettings.cacheLibraryOffline,
    );

    final store = ForkOfflineDetailStore.inScopeFolder(
      await ForkLibrarySnapshot.folderFor(host.scope),
    );
    await store.sweepTemps();
    await offers;
    final index = await store.readIndex();
    live.ready.complete(index);
    void publish(ForkCachePhase phase, {int? total}) {
      if (gen != _runGen) return;
      final t = total ?? index.total;
      status.value = ForkOfflineCacheStatus(
        phase: phase,
        done: index.items.length,
        total: t,
        bytes: index.bytes,
      );
    }

    publish(ForkCachePhase.running);

    // What the server has, from the saved lists (each refreshed first when
    // stale). Only the few fields the diff needs are kept per book.
    final wants = <String, ForkCacheWant>{};
    var complete = true;
    for (final libraryId in host.libraryIds()) {
      if (!keepGoing()) return;
      final list = await host.listOf(libraryId);
      if (list == null) {
        complete = false;
        continue;
      }
      for (final e in list) {
        final w = ForkCacheWant.fromListItem(e);
        if (w != null) wants[w.id] = w;
      }
    }
    if (!keepGoing()) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (wants.isEmpty) {
      // No list, or every list empty: most likely a server answering short,
      // so the saved library stays as it is.
      debugPrint('[OfflineCache] no books listed, nothing changed');
      publish(ForkCachePhase.idle);
      return;
    }
    final diff = forkOfflineCacheDiff(
      wants.values,
      index.items,
      complete: complete,
      previousTotal: index.trustedTotal,
      short: index.short,
      now: now,
    );
    final guardMoved =
        diff.short != index.short || diff.trustedTotal != index.trustedTotal;
    index.total = wants.length;
    index.trustedTotal = diff.trustedTotal;
    index.short = diff.short;
    index.bookFails.removeWhere((id, _) => !wants.containsKey(id));
    for (final id in diff.remove) {
      await store.deleteDetail(id);
      await _dropCovers(index.items.remove(id)?.covers ?? const []);
    }
    // Written now, so a stop during the cover check below never leaves
    // removed books counted in the size, and the short-list guard's clock
    // is kept.
    if (diff.remove.isNotEmpty || guardMoved)
      await _flush(store, index, host.scope);

    // Covers the cover cache let go of (unseen for 60 days, or pushed out)
    // are fetched again, and so are details whose file is gone (a folder
    // emptied under the index); checked once a day.
    index.pruneCoverFails(now);
    final checkCovers =
        now - index.coversCheckedAt > coverCheckEvery.inMilliseconds;
    final fetch = diff.fetch.toSet();
    final again = <String>[];
    final proxyReady = await host.api.forkCoverProxyReady();
    if (checkCovers) {
      // A copy: a sheet's offer may add a book while this loop waits.
      for (final e in index.items.entries.toList()) {
        if (fetch.contains(e.key)) continue;
        final want = wants[e.key];
        if (want == null) continue;
        if (!keepGoing()) return;
        if (!await store.hasDetail(e.key)) {
          fetch.add(e.key);
          again.add(e.key);
          continue;
        }
        if (!proxyReady) continue;
        for (final url in _coverUrls(host.api, want)) {
          final key = CoverCache.keyFor(url);
          // A cover that failed lately (gone, not an image) waits its pause.
          if (index.coverFails.containsKey(key)) continue;
          if (await CoverCache.instance.getFileFromCache(key) == null) {
            again.add(e.key);
            break;
          }
        }
      }
    }
    publish(ForkCachePhase.running);
    debugPrint(
      '[OfflineCache] ${wants.length} books: ${fetch.length} to fetch, '
      '${again.length} details or covers missing, ${diff.remove.length} removed'
      '${complete ? '' : ' (a library list is missing)'}'
      '${diff.held ? ' (the list shrank by over half: removal held)' : ''}',
    );

    var sinceFlush = 0;
    var sinceLog = 0;
    var fetched = 0;
    var failed = 0;
    // Books that failed lately are tried again after the rest, or wait out
    // their pause, so a few broken books never stop the run.
    final work = forkOrderCacheWork(
      [...diff.fetch, ...again, ...index.bookFails.keys],
      index.bookFails,
      now,
    );
    final result = await forkRunInBatches<String>(
      work,
      width: width,
      pause: pause,
      keepGoing: keepGoing,
      run: (id) async {
        final r = await _one(
          host,
          store,
          index,
          wants[id]!,
          detail: fetch.contains(id),
          covers: proxyReady,
          current: () => gen == _runGen && host.isCurrent(),
          now: now,
        );
        if (r == _Outcome.failed) {
          failed++;
          index.noteBookFail(id, now);
        } else {
          fetched++;
          index.bookFails.remove(id);
        }
        return r != _Outcome.failed;
      },
      onBatch: (_) {
        publish(ForkCachePhase.running);
        sinceLog += width;
        if (sinceLog >= _logEvery) {
          sinceLog = 0;
          debugPrint(
            '[OfflineCache] $fetched of ${work.length} done, $failed failed',
          );
        }
        sinceFlush += width;
        if (sinceFlush >= _flushEvery && mayWrite()) {
          sinceFlush = 0;
          unawaited(_flush(store, index, host.scope));
        }
      },
    );
    // Covers that failed wait out their own pause (`coverFails`), so the
    // daily check moves on without them.
    if (result.end == ForkBatchEnd.done && checkCovers && proxyReady) {
      index.coversCheckedAt = now;
    }
    if (mayWrite() &&
        await _flush(store, index, host.scope) &&
        gen == _runGen) {
      // Covers the index on disk lists are owned through it now; any it
      // doesn't (a book stopped mid-way) stay here for a turn-off.
      final left = forkCoversStillUnflushed(
        _unflushedCovers[host.scope] ?? const {},
        index.items.values,
      );
      if (left.isEmpty) {
        _unflushedCovers.remove(host.scope);
      } else {
        _unflushedCovers[host.scope] = left;
      }
    }
    debugPrint(
      '[OfflineCache] run ${result.end.name}: $fetched fetched, $failed failed, '
      '${index.items.length} saved, '
      '${(index.bytes / (1024 * 1024)).toStringAsFixed(1)} MB',
    );
    publish(
      result.end == ForkBatchEnd.stopped && !_wifi
          ? ForkCachePhase.waitingForWifi
          : ForkCachePhase.idle,
    );
  }

  List<String> _coverUrls(BookOrbitApiService api, ForkCacheWant want) {
    if (!want.hasCover) return const [];
    final cv = want.coverVersion;
    return [
      for (final slot in forkOfflineCoverSlots(
        onlySlot: api.forkOnlyCoverSlotOf(cv),
        both: forkHasBothCovers({
          'bookOrbit': {'coverVersion': cv},
        }),
        frame: want.frame,
        listSlot: () => api.forkLibraryCoverSlot(want.id),
      ))
        api.forkThumbnailUrl(want.id, slot, cv),
    ];
  }

  /// One book: its detail when [detail], then any of its covers the cover
  /// cache lacks. Nothing is written once [current] is false (another
  /// account, signed out, the setting off).
  Future<_Outcome> _one(
    ForkOfflineCacheHost host,
    ForkOfflineDetailStore store,
    ForkCacheIndex index,
    ForkCacheWant want, {
    required bool detail,
    required bool covers,
    required bool Function() current,
    required int now,
  }) async {
    final id = want.id;
    final old = index.items[id];
    var detailBytes = old?.detailBytes ?? 0;
    if (detail) {
      final Map<String, dynamic>? item;
      try {
        item = await host.api.forkOfflineDetail(id);
      } catch (e) {
        debugPrint('[OfflineCache] book $id: ${e.runtimeType}');
        return _Outcome.failed;
      }
      if (!current()) return _Outcome.done;
      if (item == null) {
        // Gone since the list was read.
        await store.deleteDetail(id);
        await _dropCovers(index.items.remove(id)?.covers ?? const []);
        return _Outcome.done;
      }
      try {
        detailBytes = await store.writeDetail(id, item);
      } catch (e) {
        debugPrint('[OfflineCache] book $id not written: $e');
        return _Outcome.failed;
      }
    }
    final owned = <String>[];
    var coverBytes = 0;
    var coverFailed = false;
    if (covers) {
      final urls = _coverUrls(host.api, want);
      final keys = {for (final u in urls) CoverCache.keyFor(u)};
      // A changed cover leaves the old picture behind: drop what this
      // feature fetched for it.
      await _dropCovers([
        for (final k in old?.covers ?? const <String>[])
          if (!keys.contains(k)) k,
      ]);
      for (final url in urls) {
        final key = CoverCache.keyFor(url);
        // Fetched by an earlier run whose index was never written (it
        // stopped offline): still this feature's, so turning off drops it.
        final ownedBefore =
            (old?.covers.contains(key) ?? false) ||
            (_unflushedCovers[host.scope]?.contains(key) ?? false);
        if (await CoverCache.instance.getFileFromCache(key) != null) {
          if (ownedBefore) owned.add(key);
          continue;
        }
        if (!forkCoverRetryDue(index.coverFails[key], now)) continue;
        if (!current()) return _Outcome.done;
        try {
          final got = await host.api.forkOfflineCoverBytes(url);
          if (got == null) {
            // The book has no cover there: asked again in a day.
            index.coverFails[key] = now;
            continue;
          }
          if (!current()) continue;
          (_unflushedCovers[host.scope] ??= {}).add(key);
          await CoverCache.instance.putFile(
            url,
            Uint8List.fromList(got.bytes),
            key: key,
            maxAge: const Duration(days: 60),
            fileExtension: _extensionOf(got.type),
          );
          owned.add(key);
          coverBytes += got.bytes.length;
          index.coverFails.remove(key);
        } catch (e) {
          // A timeout, the network or the server: tried again next run, and
          // counted toward the failures that stop a run.
          debugPrint('[OfflineCache] cover of $id: ${e.runtimeType}');
          coverFailed = true;
        }
      }
      // Covers kept from before count with their old size.
      if (owned.isNotEmpty && old != null && old.covers.isNotEmpty) {
        final kept = owned.where(old.covers.contains).length;
        coverBytes += (old.coverBytes * kept / old.covers.length).round();
      }
    } else {
      owned.addAll(old?.covers ?? const []);
      coverBytes = old?.coverBytes ?? 0;
    }
    if (!current()) return _Outcome.done;
    index.items[id] = ForkCacheEntry(
      updatedAt: want.updatedAt,
      coverVersion: want.coverVersion,
      detailBytes: detailBytes,
      coverBytes: coverBytes,
      covers: owned,
    );
    return coverFailed ? _Outcome.failed : _Outcome.done;
  }

  static String _extensionOf(String? type) => switch (type?.split(';').first) {
    'image/png' => 'png',
    'image/webp' => 'webp',
    'image/gif' => 'gif',
    _ => 'jpg',
  };

  Future<void> _dropCovers(List<String> keys) async {
    for (final k in keys) {
      try {
        await CoverCache.instance.removeFile(k);
      } catch (_) {}
    }
  }

  /// Index writes run one after another, so an older copy never lands
  /// after a newer one.
  Future<void> _flushing = Future.value();

  /// Answers whether the index was written.
  Future<bool> _flush(
    ForkOfflineDetailStore store,
    ForkCacheIndex index,
    String scope,
  ) {
    final wrote = _flushing.then((_) => _write(store, index, scope));
    _flushing = wrote;
    return wrote;
  }

  Future<bool> _write(
    ForkOfflineDetailStore store,
    ForkCacheIndex index,
    String scope,
  ) async {
    // Turned off meanwhile: the folder is being deleted, not written. The
    // setting read is the signed-in account's, so another account's run
    // writes nothing.
    if (!ForkSettings.cacheLibraryOffline ||
        ForkLibrarySnapshot.currentScope != scope) {
      return false;
    }
    try {
      await store.writeIndex(index);
      _sizeCoverCache(index.items.length);
      // The progress line, under the account the run is for.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        ScopedPrefs.keyForScope(scope, _summaryKey),
        '${index.items.length},${index.total},${index.bytes}',
      );
      return true;
    } catch (e) {
      debugPrint('[OfflineCache] index not written: $e');
      return false;
    }
  }

  /// Offers, one after another; never fails.
  Future<void> _offering = Future.value();

  /// Whether a detail offered for [scope] may be written: the setting on
  /// for the signed-in account, which is [scope], and no removal under way.
  bool _mayOffer(String scope) =>
      _removing == null &&
      ForkSettings.cacheLibraryOffline &&
      ForkLibrarySnapshot.currentScope == scope;

  /// A book's detail its sheet just fetched online (any network), saved as
  /// a run saves it (`forkOfferedDetail`) and listed in the index
  /// (`forkOfferedEntry`), so it opens offline. No request is made, and
  /// nothing is written when the saved entry is already up to date
  /// (`forkOfferUnchanged`). While a
  /// run is in flight for [scope] the entry goes into the run's own index,
  /// so neither index write drops the other's books; otherwise the index on
  /// disk is updated, before any later run reads it. Dropped while the
  /// setting is off, for another account or during a turn-off, which waits
  /// for one already writing. Errors are logged, never thrown.
  Future<void> offerDetail(String scope, Map<String, dynamic> item) {
    if (!_mayOffer(scope)) return Future.value();
    final detail = forkOfferedDetail(item);
    final want = detail == null ? null : ForkCacheWant.fromListItem(detail);
    if (detail == null || want == null) return Future.value();
    // Taken now, not when the offer's turn comes: a run that started
    // meanwhile waits for this offer, which must not wait for that run.
    final live = _live?.scope == scope ? _live : null;
    final next = _offering
        .then((_) => _offer(scope, detail, want, live))
        .catchError((Object e) {
          debugPrint('[OfflineCache] offered book not saved: $e');
        });
    _offering = next;
    return next;
  }

  Future<void> _offer(
    String scope,
    Map<String, dynamic> detail,
    ForkCacheWant want,
    _ForkLiveIndex? live,
  ) async {
    final store = ForkOfflineDetailStore.inScopeFolder(
      await ForkLibrarySnapshot.folderFor(scope),
    );
    // Off a run, index writes still queued (a run stopped on this account
    // leaves its last periodic one) land first, so this copy is not older.
    if (live == null) await _flushing;
    final index = await live?.ready.future ?? await store.readIndex();
    if (!_mayOffer(scope)) return;
    if (forkOfferUnchanged(index.items[want.id], want) &&
        await store.hasDetail(want.id)) {
      return;
    }
    final bytes = await store.writeDetail(want.id, detail);
    if (!_mayOffer(scope)) return;
    index.items[want.id] = forkOfferedEntry(index.items[want.id], want, bytes);
    if (index.total < index.items.length) index.total = index.items.length;
    if (!await _flush(store, index, scope)) return;
    final phase = status.value.phase;
    if (phase != ForkCachePhase.running && phase != ForkCachePhase.removing) {
      status.value = status.value.copyWith(
        done: index.items.length,
        total: index.total,
        bytes: index.bytes,
      );
    }
  }

  /// A book's saved detail for its sheet, or null. Only while the setting
  /// is on for [scope]: a removal the app was killed in the middle of
  /// leaves files that must not be shown.
  Future<Map<String, dynamic>?> read(String scope, String itemId) async {
    if (!forkSafeCacheId(itemId)) return null;
    if (!await ForkSettings.cacheLibraryOfflineIn(scope)) return null;
    final store = ForkOfflineDetailStore.inScopeFolder(
      await ForkLibrarySnapshot.folderFor(scope),
    );
    return store.readDetail(itemId);
  }
}

enum _Outcome { done, failed }

/// A run's index, from when the run has read it until the run ends; null
/// when the run ended first.
class _ForkLiveIndex {
  _ForkLiveIndex(this.scope);
  final String scope;
  final ready = Completer<ForkCacheIndex?>();
}
