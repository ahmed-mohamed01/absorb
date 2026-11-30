import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../api_service.dart';
import 'perf_caches.dart';
import 'story_guide_model.dart';

typedef _CachedGuide = ({StoryGuide guide, String etag});
typedef _ParsedGuide = ({StoryGuide guide, String cache});
const _largeGuideBytes = 100 * 1024;

typedef _GuideUpdate = ({StoryGuide? guide, bool changed});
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
    Directory? documentsDirectory,
    bool? debugOverride,
  }) : _directory = directory,
       _fetcher = fetcher ?? _fetchGuide,
       _documentsDirectory = documentsDirectory,
       _debugOverride = debugOverride ?? kDebugMode;

  /// One store for the reader and the book page, so they join the same
  /// refresh and read the same cache.
  static final shared = StoryGuideStore();

  final Directory? _directory;
  final Directory? _documentsDirectory;
  final bool _debugOverride;
  final StoryGuideFetcher _fetcher;
  final _refreshes = InFlightJoin<(BookOrbitApiService, String)>();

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
    String fileId,
  ) async* {
    final key = _cacheKey(serverKey, fileId);
    final file = await _cacheFile(key);
    final override = await _override(fileId);
    final kept = await _read(file, override);
    if (kept != null) yield kept.guide;

    final update = await _refreshes.run((
      api,
      key,
    ), () => _refresh(api, fileId, file, kept?.etag, override));
    if (update.changed || kept == null) yield update.guide;
  }

  Future<_GuideUpdate> _refresh(
    BookOrbitApiService api,
    String fileId,
    File? file,
    String? etag,
    Uint8List? override,
  ) async {
    final result = await _fetcher(api, fileId, etag: etag);
    switch (result) {
      case GuideFresh():
        try {
          final input = (result, override);
          final parsed = _isLarge(result.bytes, override)
              ? await compute(_decodeFresh, input)
              : _decodeFresh(input);
          if (parsed == null) return (guide: null, changed: false);
          if (file != null) await _write(file, parsed.cache);
          return (guide: parsed.guide, changed: true);
        } on FormatException {
          return (guide: null, changed: false);
        }
      case GuideMissing():
        if (file != null) {
          try {
            await file.delete();
          } on FileSystemException {
            // The stream still needs to hide the guide if disk access fails.
          }
        }
        return (guide: null, changed: true);
      case GuideNotModified():
      case GuideUnreachable():
        return (guide: null, changed: false);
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
/// [onUpdate], and so does null when the server says the guide is gone. Taking `.first` instead would cancel the watch before its
/// refresh runs. Cancel [subscription] when done.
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
