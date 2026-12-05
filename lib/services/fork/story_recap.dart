import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../api_service.dart';

/// The "Where you stopped" part of a recap. `loading` is the app's own state
/// while a fresh answer is on its way; the rest are the server's.
class StoryRecapStop {
  const StoryRecapStop(this.state, {this.text, this.cached = false, this.code});

  static const loading = StoryRecapStop('loading');
  static const skipped = StoryRecapStop('skipped');
  static const failed = StoryRecapStop('failed');

  final String state;
  final String? text;
  final bool cached;
  final String? code;

  bool get answered => state == 'ok' && (text?.isNotEmpty ?? false);

  factory StoryRecapStop.fromJson(Object? json) {
    if (json is! Map) return skipped;
    final state = json['state'];
    final text = json['text'];
    final code = json['code'];
    return StoryRecapStop(
      state is String ? state : 'skipped',
      text: text is String ? text : null,
      cached: json['cached'] == true,
      code: code is String ? code : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'state': state,
    if (text != null) 'text': text,
    if (state == 'ok') 'cached': cached,
    if (code != null) 'code': code,
  };
}

typedef StoryRecapSummary = ({String? title, String text});

class StoryRecap {
  const StoryRecap({
    required this.previously,
    required this.stop,
    required this.forCfi,
    this.chapterIndex,
    this.percentage,
    this.chapterTitle,
  });

  static const empty = StoryRecap(
    previously: [],
    stop: StoryRecapStop.skipped,
    forCfi: '',
  );

  final List<StoryRecapSummary> previously;
  final StoryRecapStop stop;
  final int? chapterIndex;

  /// 0 to 100, as the server sends it.
  final double? percentage;
  final String? chapterTitle;

  /// The reading position the answer was written for.
  final String forCfi;

  factory StoryRecap.fromJson(
    Map<String, dynamic> json, {
    required String fallbackCfi,
  }) {
    final position = json['position'];
    final place = position is Map ? position : const {};
    final index = place['chapterIndex'];
    final percentage = place['percentage'];
    final title = place['chapterTitle'];
    final cfi = place['cfi'];
    final previously = json['previously'];
    return StoryRecap(
      previously: [
        if (previously is List)
          for (final entry in previously)
            if (entry is Map && entry['text'] is String)
              (
                title: entry['title'] is String
                    ? entry['title'] as String
                    : null,
                text: entry['text'] as String,
              ),
      ],
      stop: StoryRecapStop.fromJson(json['stop']),
      chapterIndex: index is int ? index : null,
      percentage: percentage is num ? percentage.toDouble() : null,
      chapterTitle: title is String && title.isNotEmpty ? title : null,
      forCfi: cfi is String && cfi.isNotEmpty ? cfi : fallbackCfi,
    );
  }

  Map<String, dynamic> toJson() => {
    'previously': [
      for (final s in previously) {'title': s.title, 'text': s.text},
    ],
    'stop': stop.toJson(),
    'position': {
      'chapterIndex': ?chapterIndex,
      'percentage': ?percentage,
      'chapterTitle': ?chapterTitle,
      'cfi': forCfi,
    },
  };

  StoryRecap withStop(StoryRecapStop stop) => StoryRecap(
    previously: previously,
    stop: stop,
    forCfi: forCfi,
    chapterIndex: chapterIndex,
    percentage: percentage,
    chapterTitle: chapterTitle,
  );
}

typedef StoryRecapFetcher =
    Future<StoryRecapFetch> Function(
      BookOrbitApiService api,
      String fileId, {
      required bool stop,
    });

/// Keeps the last recap per server and file next to the story guides, so the
/// book page paints at once and only asks for a new answer when the reading
/// position moved.
// Views at the same saved position can all receive the answer. Only the
// latest request can touch disk, and moving on invalidates the old position.
class _RecapPosition {
  _RecapPosition(this.cfi);

  final String cfi;
  int readers = 0;
  Object? writer;
}

class StoryRecapStore {
  StoryRecapStore({Directory? directory, StoryRecapFetcher? fetcher})
    : _directory = directory,
      _fetcher = fetcher ?? _fetchRecap;

  static final shared = StoryRecapStore();

  final Directory? _directory;
  final StoryRecapFetcher _fetcher;
  final _positions = <(String, String), _RecapPosition>{};

  Future<void> invalidate(String serverKey, String fileId) async {
    final file = await _file(serverKey, fileId);
    _positions.remove((serverKey, fileId));
    _delete(file);
  }

  /// [full] asks for a new answer even at the stored position ("Try again").
  Stream<StoryRecap> watch(
    BookOrbitApiService api,
    String serverKey,
    String fileId,
    String currentCfi, {
    bool offline = false,
    bool full = false,
  }) async* {
    final key = (serverKey, fileId);
    final previous = _positions[key];
    final position = previous?.cfi == currentCfi
        ? previous!
        : _positions[key] = _RecapPosition(currentCfi);
    position.readers++;
    final writer = Object();
    position.writer = writer;
    bool isCurrent() => identical(_positions[key], position);
    bool canWrite() => isCurrent() && identical(position.writer, writer);

    try {
      final file = await _file(serverKey, fileId);
      final saved = await _read(file);
      if (!isCurrent()) return;
      final kept = saved?.forCfi == currentCfi ? saved : null;
      final reuse = !full && kept != null && kept.stop.state != 'skipped';
      if (kept != null) {
        yield full && !offline ? kept.withStop(StoryRecapStop.loading) : kept;
      }
      if (offline || !isCurrent()) return;

      var result = await _fetcher(api, fileId, stop: !reuse);
      var retried = false;
      while (isCurrent()) {
        switch (result) {
          case RecapFresh():
            if (result.json['state'] == 'no-position') {
              if (canWrite()) _delete(file);
              yield StoryRecap.empty;
              return;
            }
            final placed = _positionCfi(result.json);
            var recap = StoryRecap.fromJson(
              result.json,
              fallbackCfi: currentCfi,
            );
            if (recap.stop.state == 'skipped') {
              if (reuse &&
                  !retried &&
                  placed != null &&
                  placed == kept.forCfi) {
                recap = recap.withStop(kept.stop);
              } else if (!retried) {
                retried = true;
                result = await _fetcher(api, fileId, stop: true);
                continue;
              }
            }
            final keepPlaced = placed == null && saved?.chapterIndex != null;
            if (file != null && !keepPlaced && recap.stop.state != 'skipped') {
              await _write(file, recap, canWrite);
            }
            if (isCurrent()) yield recap;
            return;
          case RecapDenied():
            if (canWrite()) _delete(file);
            yield StoryRecap.empty;
            return;
          case RecapUnreachable():
            if (full && kept != null)
              yield kept.withStop(StoryRecapStop.failed);
            return;
        }
      }
    } finally {
      if (--position.readers == 0 && isCurrent()) _positions.remove(key);
    }
  }

  Future<File?> _file(String serverKey, String fileId) async {
    try {
      final directory = _directory ?? await getApplicationSupportDirectory();
      final key = sha256
          .convert(utf8.encode(jsonEncode(['recap', serverKey, fileId])))
          .toString();
      return File('${directory.path}/story_guides/recap-$key.json');
    } catch (_) {
      return null;
    }
  }

  Future<StoryRecap?> _read(File? file) async {
    if (file == null) return null;
    try {
      final value = jsonDecode(await file.readAsString());
      if (value is! Map<String, dynamic>) return null;
      final recap = value['recap'];
      final forCfi = value['forCfi'];
      if (recap is! Map<String, dynamic> || forCfi is! String) return null;
      return StoryRecap.fromJson(recap, fallbackCfi: forCfi);
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _write(
    File file,
    StoryRecap recap,
    bool Function() isCurrent,
  ) async {
    try {
      await file.parent.create(recursive: true);
      final temp = await file.parent.createTemp('.write-');
      try {
        final pending = File('${temp.path}/recap.json');
        await pending.writeAsString(
          jsonEncode({'recap': recap.toJson(), 'forCfi': recap.forCfi}),
          flush: true,
        );
        if (isCurrent()) pending.renameSync(file.path);
      } finally {
        await temp.delete(recursive: true);
      }
    } on FileSystemException {
      // The fetched recap still shows when the disk refuses it.
    }
  }

  void _delete(File? file) {
    if (file == null) return;
    try {
      file.deleteSync();
    } on FileSystemException {
      // Nothing stored, or the disk refused: the stream still hides the card.
    }
  }
}

String? _positionCfi(Map<String, dynamic> json) {
  final position = json['position'];
  final cfi = position is Map ? position['cfi'] : null;
  return cfi is String && cfi.isNotEmpty ? cfi : null;
}

Future<StoryRecapFetch> _fetchRecap(
  BookOrbitApiService api,
  String fileId, {
  required bool stop,
}) => api.storyRecap(fileId, stop: stop);
