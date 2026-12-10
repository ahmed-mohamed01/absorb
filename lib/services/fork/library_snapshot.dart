import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../user_account_service.dart';
import 'cover_cache.dart';
import 'offline_library_cache_store.dart';
import 'snapshot_scope.dart';

// Fork-owned: what the app last fetched for a library, kept on disk so Home
// and the Library tab open whole on a cold start and browse offline. One
// folder per account (`library_snapshot/<sha1 of the account scope>/`), one
// JSON file per library and kind:
//   home_<library>.json    Home's shelves as last fetched
//   items_<library>.json   every item of the library, stripped
//   series_<library>.json  every series of the library, stripped
//   details/               Cache Library for offline viewing's books
//                          (offline_library_cache_store.dart)
// Nothing here is held in memory: files are read when asked for and decoded
// off the UI thread. See FORK_NOTES.md.

class ForkLibrarySnapshot {
  ForkLibrarySnapshot._();

  static const int version = 1;

  /// Most items or series kept per library, so a huge library can't fill the
  /// disk or, offline, the grid's memory.
  static const int maxEntries = 5000;

  /// A full item list older than this is fetched again even when the
  /// library's total hasn't moved (edits, covers, new metadata).
  static const Duration maxAge = Duration(hours: 24);

  /// The cheap staleness probe (one item, for the total) runs at most this
  /// often per library.
  static const Duration probeEvery = Duration(minutes: 10);

  /// After a probe or refetch failed, the next try waits this long.
  static const Duration retryAfter = Duration(minutes: 2);

  /// The signed-in account's scope, the same key ScopedPrefs uses.
  static String get currentScope => UserAccountService().activeScopeKey;

  static Directory? _root;

  // Global keys (not per account): the snapshot folder, which never moves,
  // and per account the Home last saved. Both let a cold start go straight
  // to the file: path_provider's answer waits behind the plugins' startup
  // calls (up to 2 s seen on the emulator) and listing the folder costs more.
  static const _rootKey = 'fork_library_snapshot_root';
  static const _lastHomeKey = 'fork_library_snapshot_home';

  static Future<Directory> _dir(String scope) async {
    var root = _root;
    if (root == null) {
      final prefs = await SharedPreferences.getInstance();
      var path = prefs.getString(_rootKey);
      // An iOS update moves the app's container, so a kept path can go
      // stale: ask again when its parent is gone.
      if (path != null && !Directory(path).parent.existsSync()) path = null;
      if (path == null) {
        path =
            '${(await getApplicationSupportDirectory()).path}/library_snapshot';
        await prefs.setString(_rootKey, path);
      }
      root = _root = Directory(path);
    }
    return Directory('${root.path}/${forkSnapshotFolder(scope)}');
  }

  /// The account's snapshot folder (which may not exist yet).
  static Future<Directory> folderFor(String scope) => _dir(scope);

  /// Takes one cover out of the cover cache; tests set their own.
  @visibleForTesting
  static Future<void> Function(String key)? removeCover;

  /// The covers Cache Library for offline viewing downloaded for an account
  /// whose folder is being deleted: the folder only holds their keys.
  static Future<void> _dropOfflineCovers(Directory folder) async {
    final keys = await ForkOfflineDetailStore.inScopeFolder(folder).deleteAll();
    final remove = removeCover ?? (k) => CoverCache.instance.removeFile(k);
    for (final k in keys) {
      try {
        await remove(k);
      } catch (_) {}
    }
  }

  /// The account's Home shelves as last saved, with the Home's id. Decoded
  /// on this isolate: the file is small and read at startup.
  static Future<({String homeId, SnapshotData snap})?> readLastHome(
    String scope,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final homeId = prefs.getString('$_lastHomeKey:$scope');
    if (homeId == null) return null;
    final snap = await read(scope, 'home', homeId, inline: true);
    return snap == null ? null : (homeId: homeId, snap: snap);
  }

  /// Deletes the saved libraries of accounts no longer on the phone (an
  /// account removed, or signed out of and gone from the list) and their
  /// last-Home keys. Runs at an account load and at startup. While the
  /// account list in memory is empty it reads the saved one: an empty saved
  /// list with nobody signed in removes every account's files; a list not
  /// saved or unreadable removes nothing.
  static Future<void> pruneRemovedAccounts() async {
    try {
      final accounts = UserAccountService().accounts;
      if (accounts.isNotEmpty) {
        await prune([for (final a in accounts) a.scopeKey, currentScope]);
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      if (!forkNoAccountsSaved(prefs.getString(_accountsKey))) return;
      // A session the list doesn't name keeps its own files.
      final signedIn = (prefs.getString('token') ?? '').isNotEmpty;
      final scope = currentScope;
      if (signedIn && scope.isEmpty) return;
      await prune(signedIn ? [scope] : const [], everything: !signedIn);
    } catch (e) {
      debugPrint('[Snapshot] prune failed: $e');
    }
  }

  /// `UserAccountService`'s saved account list.
  static const _accountsKey = 'saved_accounts';

  /// Deletes the folders of accounts not in [scopes]; with [everything],
  /// every folder (no account left on the phone).
  static Future<void> prune(
    Iterable<String> scopes, {
    bool everything = false,
  }) async {
    try {
      final known = scopes.toList();
      final root = (await _dir('-')).parent;
      if (!await root.exists()) return;
      final folders = [
        await for (final e in root.list())
          if (e is Directory) e.uri.pathSegments.lastWhere((p) => p.isNotEmpty),
      ];
      for (final f
          in everything ? folders : forkOrphanFolders(folders, known)) {
        debugPrint('[Snapshot] removing a removed account\'s saved library');
        await _dropOfflineCovers(Directory('${root.path}/$f'));
        await Directory('${root.path}/$f').delete(recursive: true);
      }
      if (known.isEmpty && !everything) return;
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys().toList()) {
        if (k.startsWith('$_lastHomeKey:') &&
            (everything ||
                !known.contains(k.substring(_lastHomeKey.length + 1)))) {
          await prefs.remove(k);
        }
      }
    } catch (e) {
      debugPrint('[Snapshot] prune failed: $e');
    }
  }

  static String _safe(String id) =>
      id.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');

  static Future<File> _file(
    String scope,
    String kind,
    String libraryId,
  ) async =>
      File('${(await _dir(scope)).path}/${kind}_${_safe(libraryId)}.json');

  /// Reads one snapshot. Null when there is none, it is unreadable, or it was
  /// written by another version.
  static Future<SnapshotData?> read(
    String scope,
    String kind,
    String libraryId, {
    bool inline = false,
  }) async {
    try {
      final file = await _file(scope, kind, libraryId);
      if (!await file.exists()) return null;
      final text = await file.readAsString();
      // A small file (Home's shelves) decodes faster here than an isolate
      // starts, and on a cold start every frame of that wait is shimmer.
      if (inline) return _decode(text);
      return await compute(_decode, text);
    } catch (e) {
      debugPrint('[Snapshot] read $kind $libraryId failed: $e');
      return null;
    }
  }

  /// Only the header (saved time and total), without decoding the list.
  static Future<SnapshotData?> readHeader(
    String scope,
    String kind,
    String libraryId,
  ) async {
    try {
      final file = await _file(scope, kind, libraryId);
      if (!await file.exists()) return null;
      final raf = await file.open();
      try {
        final head = utf8.decode(await raf.read(160), allowMalformed: true);
        return headerOf(head);
      } finally {
        await raf.close();
      }
    } catch (_) {
      return null;
    }
  }

  /// The write under way per file; a new one waits for it, so two saves of
  /// the same file never race on the rename.
  static final Map<String, Future<void>> _writing = {};
  static int _tmpSeq = 0;

  static Future<void> write(
    String scope,
    String kind,
    String libraryId,
    List<dynamic> entries, {
    int? total,
  }) {
    final key = '$scope/$kind/$libraryId';
    final previous = _writing[key] ?? Future<void>.value();
    late final Future<void> next;
    next = previous
        .then((_) => _write(scope, kind, libraryId, entries, total))
        .whenComplete(() {
          if (identical(_writing[key], next)) _writing.remove(key);
        });
    _writing[key] = next;
    return next;
  }

  static final Set<String> _swept = {};

  /// Temp files a kill left between the write and the rename: another
  /// process's (its pid is in the name), never this one's, which may be
  /// being written for another file right now.
  static Future<void> _sweepTemps(Directory dir) async {
    try {
      await for (final e in dir.list()) {
        if (e is File &&
            e.path.endsWith('.tmp') &&
            !e.path.contains('.${pid}_')) {
          await e.delete();
        }
      }
    } catch (_) {}
  }

  static Future<void> _write(
    String scope,
    String kind,
    String libraryId,
    List<dynamic> entries,
    int? total,
  ) async {
    try {
      final file = await _file(scope, kind, libraryId);
      await file.parent.create(recursive: true);
      if (_swept.add(file.parent.path)) await _sweepTemps(file.parent);
      final text = await compute(_encode, <String, dynamic>{
        'v': version,
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'total': total ?? entries.length,
        'kind': kind,
        'data': entries,
      });
      if (kind == 'home') {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('$_lastHomeKey:$scope', libraryId);
      }
      final tmp = File('${file.path}.${pid}_${_tmpSeq++}.tmp');
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(file.path);
    } catch (e) {
      debugPrint('[Snapshot] write $kind $libraryId failed: $e');
    }
  }

  // Header fields come first in the encoded map, so the first bytes hold them.
  static String _encode(Map<String, dynamic> m) => jsonEncode(m);

  static SnapshotData? _decode(String text) {
    final m = jsonDecode(text);
    if (m is! Map || m['v'] != version) return null;
    final data = m['data'];
    if (data is! List) return null;
    return SnapshotData(
      savedAt: DateTime.fromMillisecondsSinceEpoch(
        (m['savedAt'] as num?)?.toInt() ?? 0,
      ),
      total: (m['total'] as num?)?.toInt() ?? data.length,
      data: data,
    );
  }

  @visibleForTesting
  static SnapshotData? headerOf(String head) {
    final v = RegExp(r'"v":(\d+)').firstMatch(head);
    final saved = RegExp(r'"savedAt":(\d+)').firstMatch(head);
    final total = RegExp(r'"total":(\d+)').firstMatch(head);
    if (v == null || int.parse(v.group(1)!) != version || saved == null) {
      return null;
    }
    return SnapshotData(
      savedAt: DateTime.fromMillisecondsSinceEpoch(int.parse(saved.group(1)!)),
      total: total == null ? 0 : int.parse(total.group(1)!),
      data: const [],
    );
  }

  /// Whether the full list should be fetched again.
  static bool isStale(SnapshotData? header, {int? serverTotal, DateTime? now}) {
    if (header == null) return true;
    if (serverTotal != null && serverTotal != header.total) return true;
    return (now ?? DateTime.now()).difference(header.savedAt) > maxAge;
  }

  /// [series] with each book that lacks them given the cover version
  /// (`bookOrbit.coverVersion`) and library its entry in [items] has. A
  /// series' books are stubs without them, and a cover URL needs both: the
  /// Series tab opened first offline would otherwise miss the cached covers.
  static List<dynamic> fillSeriesCovers(
    List<dynamic> series,
    List<dynamic> items,
  ) {
    final byId = <String, Map>{
      for (final i in items)
        if (i is Map && i['id'] is String) i['id'] as String: i,
    };
    if (byId.isEmpty) return series;
    Map fill(Map book) {
      final item = byId[book['id']];
      if (item == null) return book;
      final bo = book['bookOrbit'];
      final cv = item['bookOrbit'] is Map
          ? (item['bookOrbit'] as Map)['coverVersion']
          : null;
      final lib = item['libraryId'];
      final needsCv =
          cv is String && !(bo is Map && bo['coverVersion'] is String);
      final libOf = book['libraryId'];
      final needsLib =
          lib is String &&
          lib.isNotEmpty &&
          (libOf is! String || libOf.isEmpty);
      if (!needsCv && !needsLib) return book;
      return <String, dynamic>{
        ...book.cast<String, dynamic>(),
        if (needsCv)
          'bookOrbit': <String, dynamic>{
            if (bo is Map) ...bo.cast<String, dynamic>(),
            'coverVersion': cv,
          },
        if (needsLib) 'libraryId': lib,
      };
    }

    return [
      for (final s in series)
        if (s is Map && s['books'] is List)
          <String, dynamic>{
            ...s.cast<String, dynamic>(),
            'books': [
              for (final b in s['books'] as List) b is Map ? fill(b) : b,
            ],
          }
        else
          s,
    ];
  }

  // Keys that weigh a lot and that no shelf, tile or sheet shows from a list.
  static const _heavy = {
    'description',
    'descriptionPlain',
    'chapters',
    'tracks',
    'audioFiles',
    'libraryFiles',
    'episodes',
  };

  /// A copy of [value] without the heavy keys, at any depth, except those
  /// in [keep].
  static dynamic strip(dynamic value, {Set<String> keep = const {}}) {
    if (value is Map) {
      return <String, dynamic>{
        for (final e in value.entries)
          if (!_heavy.contains(e.key) || keep.contains(e.key))
            e.key.toString(): strip(e.value, keep: keep),
      };
    }
    if (value is List) return [for (final v in value) strip(v, keep: keep)];
    return value;
  }
}

class SnapshotData {
  final DateTime savedAt;
  final int total;
  final List<dynamic> data;

  const SnapshotData({
    required this.savedAt,
    required this.total,
    required this.data,
  });
}
