import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api_service.dart';
import 'perf_caches.dart';
import 'reading_guide_status.dart';
import 'story_guide_model.dart';
import 'story_guide_socket.dart';
import 'story_recap.dart';

typedef _CachedGuide = ({StoryGuide guide, String etag});
typedef _ParsedGuide = ({StoryGuide guide, String cache});
const _largeGuideBytes = 100 * 1024;

typedef _GuideUpdate = ({String key, StoryGuide? guide, bool contentChanged});
typedef StoryGuideFetcher =
    Future<StoryGuideFetch> Function(
      BookOrbitApiService api,
      String fileId, {
      String? etag,
    });

class StoryGuideStore {
  StoryGuideStore({
    Directory? directory,
    StoryGuideFetcher? fetcher,
    StoryRecapStore? recapStore,
    Directory? documentsDirectory,
    bool? debugOverride,
  }) : _directory = directory,
       _fetcher = fetcher ?? _fetchGuide,
       _recaps =
           recapStore ??
           (directory == null
               ? StoryRecapStore.shared
               : StoryRecapStore(directory: directory)),
       _documentsDirectory = documentsDirectory,
       _debugOverride = debugOverride ?? kDebugMode;

  /// One store for the reader and the book page, so they join the same
  /// refresh and read the same cache.
  static final shared = StoryGuideStore();

  final Directory? _directory;
  final Directory? _documentsDirectory;
  final bool _debugOverride;
  final StoryGuideFetcher _fetcher;
  final StoryRecapStore _recaps;
  final _refreshes = InFlightJoin<String>();
  final _updates = StreamController<_GuideUpdate>.broadcast(sync: true);

  Stream<void> contentChanges(String serverKey, String fileId) {
    final key = _cacheKey(serverKey, fileId);
    return _updates.stream
        .where((event) => event.key == key && event.contentChanged)
        .map<void>((_) {});
  }

  Future<StoryGuide?> cached(String serverKey, String fileId) async {
    final file = await _cacheFile(_cacheKey(serverKey, fileId));
    return (await _read(file, await _override(fileId)))?.guide;
  }

  /// When the cached guide for [fileId] was written, or null without one.
  Future<DateTime?> savedAt(String serverKey, String fileId) async {
    final file = await _cacheFile(_cacheKey(serverKey, fileId));
    if (file == null) return null;
    try {
      final stat = await file.stat();
      return stat.type == FileSystemEntityType.notFound ? null : stat.modified;
    } on FileSystemException {
      return null;
    }
  }

  Stream<StoryGuide?> watch(
    BookOrbitApiService api,
    String serverKey,
    String fileId, {
    int? bookId,
    bool offline = false,
    bool live = false,
    bool recheck = false,
  }) async* {
    final key = _cacheKey(serverKey, fileId);
    final file = await _cacheFile(key);
    final override = await _override(fileId);
    final prefs = bookId == null ? null : await SharedPreferences.getInstance();
    final provenanceKey = 'fork_guide_provenance:$key';
    if (offline) {
      final kept = await _read(file, override);
      if (kept != null) yield _withSavedProvenance(kept, prefs, provenanceKey);
      return;
    }

    yield* Stream<StoryGuide?>.multi((out) {
      var emitted = false;
      final updates = _updates.stream.where((event) => event.key == key).listen(
        (event) {
          emitted = true;
          out.add(event.guide);
        },
      );
      StreamSubscription<StoryGuideEvent>? socket;
      Timer? poll;
      Timer? debounce;
      var closed = false;
      var running = false;
      var pending = false;
      Future<void> refresh({bool recheck = false}) async {
        if (closed) return;
        if (running) {
          pending = true;
          return;
        }
        running = true;
        try {
          do {
            pending = false;
            var started = false;
            Future<void> load() {
              started = true;
              return _refresh(
                api,
                key,
                serverKey,
                fileId,
                bookId,
                file,
                override,
                prefs,
                provenanceKey,
              );
            }

            await _refreshes.run(key, load);
            if (!closed && recheck && !started) {
              // The joined read could have started before the change event.
              await _refreshes.run(key, load);
            }
          } while (!closed && pending);
          if (!closed && !emitted) {
            // A refresh may have joined after another view received the payload.
            final saved = await _read(file, override);
            if (!closed && !emitted) {
              emitted = true;
              out.add(
                saved == null
                    ? null
                    : _withSavedProvenance(saved, prefs, provenanceKey),
              );
            }
          }
        } catch (error, stack) {
          if (!closed) out.addError(error, stack);
        } finally {
          running = false;
          if (!closed && !live) out.close();
        }
      }

      out.onCancel = () async {
        closed = true;
        poll?.cancel();
        debounce?.cancel();
        await Future.wait([
          updates.cancel(),
          if (socket != null) socket!.cancel(),
        ]);
      };
      Future<void> start() async {
        // Listen before reading disk so a concurrent refresh cannot pass a new
        // watcher between its cache read and its subscription.
        final kept = await _read(file, override);
        if (closed) return;
        if (!emitted && kept != null) {
          emitted = true;
          out.add(_withSavedProvenance(kept, prefs, provenanceKey));
        }
        await refresh(recheck: recheck);
      }

      unawaited(start());
      if (live) {
        poll = Timer.periodic(
          const Duration(minutes: 1),
          (_) => unawaited(refresh()),
        );
        if (bookId != null) {
          unawaited(
            api
                .supportsStoryGuideCopies()
                .then((supported) {
                  if (closed || !supported) return;
                  socket = watchStoryGuide(api, bookId).listen((event) {
                    if (event != StoryGuideEvent.changed) return;
                    debounce?.cancel();
                    debounce = Timer(
                      const Duration(milliseconds: 150),
                      () => unawaited(refresh(recheck: true)),
                    );
                  });
                })
                .catchError((Object _) {}),
          );
        }
      }
    });
  }

  Future<void> _refresh(
    BookOrbitApiService api,
    String key,
    String serverKey,
    String fileId,
    int? bookId,
    File? file,
    Uint8List? override,
    SharedPreferences? prefs,
    String provenanceKey,
  ) async {
    final kept = await _read(file, override);
    var current = await _apply(
      await _fetcher(api, fileId, etag: kept?.etag),
      key,
      serverKey,
      fileId,
      file,
      override,
      kept,
    );
    final id = int.tryParse(fileId);
    if (current == null || bookId == null || id == null) return;

    for (var attempt = 0; attempt < 2 && current != null; attempt++) {
      final reply = await api.storyGuideStatus(bookId, id);
      final json = reply.json;
      final status =
          reply.code == 200 &&
              json is Map &&
              (!json.containsKey('fileId') || json['fileId'] == id)
          ? ReadingGuideStatus.fromJson(reply.json)
          : null;
      if (status == null || !status.hasGuide) return;
      final previous = _withSavedProvenance(current, prefs, provenanceKey);
      final provenance = status.provenance;
      if (previous.provenanceKnown && previous.provenance == provenance) return;

      // Status and content have different validators. Confirm the same payload
      // was current on both sides of the status read before applying its origin.
      final checked = await _fetcher(api, fileId, etag: current.etag);
      if (checked is GuideNotModified) {
        await prefs?.setString(
          provenanceKey,
          jsonEncode([current.etag, provenance]),
        );
        _updates.add((
          key: key,
          guide: current.guide.withProvenance(provenance),
          contentChanged: false,
        ));
        return;
      }
      final next = await _apply(
        checked,
        key,
        serverKey,
        fileId,
        file,
        override,
        current,
      );
      if (next?.etag == current.etag) return;
      current = next;
    }
  }

  StoryGuide _withSavedProvenance(
    _CachedGuide cached,
    SharedPreferences? prefs,
    String key,
  ) {
    final saved = prefs?.getString(key);
    if (saved != null) {
      try {
        final value = jsonDecode(saved);
        if (value is List &&
            value.length == 2 &&
            value.first == cached.etag &&
            (value.last == null || value.last is String)) {
          return cached.guide.withProvenance(value.last as String?);
        }
      } on FormatException {
        // Older versions stored unversioned provenance.
      }
    }
    return cached.guide;
  }

  Future<_CachedGuide?> _apply(
    StoryGuideFetch result,
    String key,
    String serverKey,
    String fileId,
    File? file,
    Uint8List? override,
    _CachedGuide? kept,
  ) async {
    switch (result) {
      case GuideFresh():
        if (result.etag == kept?.etag) return kept;
        try {
          final input = (result, override);
          final parsed = _isLarge(result.bytes, override)
              ? await compute(_decodeFresh, input)
              : _decodeFresh(input);
          if (parsed == null) return kept;
          final current = (guide: parsed.guide, etag: result.etag);
          if (file != null) await _write(file, parsed.cache);
          if (kept != null) await _recaps.invalidate(serverKey, fileId);
          _updates.add((
            key: key,
            guide: current.guide,
            contentChanged: kept != null,
          ));
          return current;
        } on FormatException {
          return kept;
        }
      case GuideMissing():
        // Only a body BookOrbit did not write (a proxy, say) is 'unknown';
        // that says nothing about the guide, so the cached one stays.
        if (result.reason == 'unknown') return kept;
        if (file != null && kept != null) {
          try {
            await file.delete();
          } on FileSystemException {
            // The stream still needs to hide the guide if disk access fails.
          }
        }
        if (kept != null) await _recaps.invalidate(serverKey, fileId);
        _updates.add((key: key, guide: null, contentChanged: kept != null));
        return null;
      case GuideNotModified():
        return kept;
      case GuideUnreachable():
        return null;
    }
  }

  Future<File?> _cacheFile(String key) async {
    try {
      final directory = _directory ?? await getApplicationSupportDirectory();
      return File('${directory.path}/story_guides/$key.json');
    } catch (_) {
      return null;
    }
  }

  /// Debug builds only: a hand-made chronicle at
  /// `<documents>/constellations/chronicle-<fileId>.json` replaces the
  /// payload's own. It never touches the stored copy or its ETag.
  Future<Uint8List?> _override(String fileId) async {
    if (!_debugOverride) return null;
    try {
      final directory =
          _documentsDirectory ?? await getApplicationDocumentsDirectory();
      final file = File(
        '${directory.path}/constellations/chronicle-$fileId.json',
      );
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<_CachedGuide?> _read(File? file, Uint8List? override) async {
    if (file == null) return null;
    try {
      final bytes = await file.readAsBytes();
      return _isLarge(bytes, override)
          ? await compute(_decodeCache, (bytes, override))
          : _decodeCache((bytes, override));
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _write(File file, String json) async {
    try {
      await file.parent.create(recursive: true);
      final temp = await file.parent.createTemp('.write-');
      try {
        // Commit the payload and validator together so they cannot fall out of sync.
        final pending = File('${temp.path}/guide.json');
        await pending.writeAsString(json, flush: true);
        await pending.rename(file.path);
      } finally {
        await temp.delete(recursive: true);
      }
    } on FileSystemException {
      // Disk failures must leave the fetched guide available to this reader.
    }
  }
}

Future<StoryGuideFetch> _fetchGuide(
  BookOrbitApiService api,
  String fileId, {
  String? etag,
}) => api.storyGuide(fileId, etag: etag);

String _cacheKey(String serverKey, String fileId) =>
    sha256.convert(utf8.encode(jsonEncode([serverKey, fileId]))).toString();

bool _isLarge(Uint8List bytes, Uint8List? override) =>
    bytes.length + (override?.length ?? 0) >= _largeGuideBytes;

StoryGuide _buildGuide(Map<String, dynamic> json, Uint8List? override) {
  if (override != null) {
    try {
      final chronicle = jsonDecode(utf8.decode(override));
      if (chronicle is Map<String, dynamic>) {
        return StoryGuide.fromJson({...json, 'chronicle': chronicle});
      }
    } on FormatException {
      // The debug file may be an unfinished edit.
    }
  }
  return StoryGuide.fromJson(json);
}

_ParsedGuide? _decodeFresh((GuideFresh, Uint8List?) input) {
  final (fresh, override) = input;
  final json = jsonDecode(utf8.decode(fresh.bytes));
  if (json is! Map<String, dynamic>) return null;
  return (
    guide: _buildGuide(json, override),
    cache: jsonEncode({'guide': json, 'etag': fresh.etag}),
  );
}

_CachedGuide? _decodeCache((Uint8List, Uint8List?) input) {
  final (bytes, override) = input;
  final value = jsonDecode(utf8.decode(bytes));
  if (value is! Map<String, dynamic>) return null;
  final json = value['guide'];
  final etag = value['etag'];
  if (json is! Map<String, dynamic> || etag is! String || etag.isEmpty) {
    return null;
  }
  return (guide: _buildGuide(json, override), etag: etag);
}

/// The first guide [guides] yields (null when it ends without one), with the
/// subscription kept open so a newer guide from the refresh reaches
/// [onUpdate], and so does null when the server says the guide is gone.
/// Cancel [subscription] when done.
({Future<StoryGuide?> first, StreamSubscription<StoryGuide?> subscription})
followGuides(
  Stream<StoryGuide?> guides,
  void Function(StoryGuide? guide) onUpdate,
) {
  final first = Completer<StoryGuide?>();
  final subscription = guides.listen(
    (guide) {
      if (!first.isCompleted) {
        first.complete(guide);
      } else {
        onUpdate(guide);
      }
    },
    onError: (Object e) {
      debugPrint('[StoryGuideStore] watch failed: $e');
      if (!first.isCompleted) first.complete(null);
    },
    onDone: () {
      if (!first.isCompleted) first.complete(null);
    },
  );
  return (first: first.future, subscription: subscription);
}
