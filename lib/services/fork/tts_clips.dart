// Fork-owned: BookOrbit's sentence clips, fetched ahead of the one being
// heard and kept for a while, so a drop in the connection is rarely heard.
// Plain Dart with the fetch, the drop and the wait handed in, so the reading
// ahead is tested without a server or a clock. See FORK_NOTES.md.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'tts_settings.dart';

/// How many sentences are asked for ahead of the one heard: about two
/// minutes of reading.
const kForkTtsReadAhead = 24;

/// Clips kept: those read ahead, the one heard and a few just heard.
const kForkTtsKeptClips = kForkTtsReadAhead + 8;

/// How long one request is waited for. A request that stalls (a dead
/// connection after a network switch hangs until the HTTP client's 60 s) is
/// left behind and asked for afresh, rather than waited on by every retry.
const kForkTtsAttemptTimeout = Duration(seconds: 15);

/// Failures in a row after which reading ahead rests until the next
/// sentence starts: paused and offline, it would otherwise ask forever.
const kForkTtsAheadTries = 5;

/// The wait before a sentence read ahead is asked for again after its
/// [fails]th failure: 2 s, doubling, at most 16 s.
Duration forkTtsAheadWait(int fails) =>
    Duration(seconds: 2 << fails.clamp(0, 3));

/// One sentence's clip: its [key] (voice, speed and text) and how to fetch
/// it. The fetch keeps the voice it was made with, so a sample played in
/// another voice meanwhile does not change it. It answers null for a
/// failure worth asking again, and throws [ForkTtsRefused] when the server
/// will never read it.
typedef ForkTtsClipAsk<T> = ({String key, Future<T?> Function() fetch});

class ForkTtsClips<T extends Object> {
  ForkTtsClips({
    required this.drop,
    this.kept = kForkTtsKeptClips,
    this.attempt = kForkTtsAttemptTimeout,
    this.tries = kForkTtsAheadTries,
    Future<void> Function(Duration)? sleep,
  }) : _sleep = sleep ?? Future<void>.delayed;

  /// Lets go of a clip no longer kept (deletes its file).
  final void Function(T clip) drop;
  final int kept;
  final Duration attempt;
  final int tries;
  final Future<void> Function(Duration) _sleep;

  // In use order, least recent first (a map keeps insertion order, and a
  // clip asked for again is moved to the end).
  final _clips = <String, Future<T?>>{};
  final _refused = <String>{};
  List<ForkTtsClipAsk<T>> _ahead = const [];
  int _gen = 0;
  bool _pumping = false;
  bool _disposed = false;
  Completer<void>? _wake;

  /// The clip being heard: never let go while it plays.
  String? holding;

  bool refused(String key) => _refused.contains(key);

  /// Whether reading ahead is going on (for tests).
  @visibleForTesting
  bool get pumping => _pumping;

  /// The keys kept, least recently used first (for tests).
  @visibleForTesting
  List<String> get keys => _clips.keys.toList();

  /// [ask]'s clip: the one kept or on its way, else fetched now. Null when
  /// the fetch failed, was refused or took longer than [attempt]; the next
  /// ask then sends a new request.
  Future<T?> clip(ForkTtsClipAsk<T> ask) {
    final key = ask.key;
    if (_disposed || _refused.contains(key)) return Future.value(null);
    final had = _clips.remove(key);
    if (had != null) {
      _clips[key] = had;
      return had;
    }
    final f = _get(ask);
    _clips[key] = f;
    unawaited(
      f.then((c) {
        if (c == null && identical(_clips[key], f)) _clips.remove(key);
      }),
    );
    _trim();
    return f;
  }

  Future<T?> _get(ForkTtsClipAsk<T> ask) async {
    final pending = ask.fetch();
    try {
      final c = await pending.timeout(attempt);
      if (c != null && _disposed) {
        drop(c);
        return null;
      }
      return c;
    } on TimeoutException {
      debugPrint('[TTS] the server is slow to answer, asking afresh');
      // Left to finish on its own. A late answer is kept when nothing newer
      // stands for its sentence, so the server's work isn't thrown away.
      final key = ask.key;
      unawaited(
        pending.then(
          (c) {
            if (c == null) return;
            if (_disposed || _clips.containsKey(key)) {
              drop(c);
            } else {
              _clips[key] = Future.value(c);
              _trim();
            }
          },
          onError: (Object e) {
            if (e is ForkTtsRefused) _refused.add(key);
          },
        ),
      );
      return null;
    } on ForkTtsRefused {
      debugPrint('[TTS] the server will not read a sentence, passing it by');
      _refused.add(ask.key);
      return null;
    } catch (e) {
      debugPrint('[TTS] server clip failed: $e');
      return null;
    }
  }

  void _trim() {
    if (_clips.length <= kept) return;
    final keep = {holding, for (final a in _ahead) a.key};
    for (final key in _clips.keys.toList()) {
      if (_clips.length <= kept) break;
      if (keep.contains(key)) continue;
      final old = _clips.remove(key)!;
      unawaited(
        old.then((c) {
          if (c != null) drop(c);
        }),
      );
    }
  }

  /// The sentences wanted next, in order. They are fetched one at a time,
  /// so the server is not handed two minutes of sentences at once; one that
  /// fails is asked again after a growing wait, and a new list (the next
  /// sentence, a jump) starts over at once, even mid-wait.
  void readAhead(List<ForkTtsClipAsk<T>> ahead) {
    if (_disposed) return;
    _ahead = ahead;
    _gen++;
    final w = _wake;
    _wake = null;
    if (w != null && !w.isCompleted) w.complete();
    if (!_pumping && ahead.isNotEmpty) unawaited(_pump());
  }

  Future<void> _pump() async {
    _pumping = true;
    try {
      var gen = -1;
      var i = 0;
      var fails = 0;
      while (!_disposed) {
        if (gen != _gen) {
          gen = _gen;
          i = 0;
          fails = 0;
        }
        if (i >= _ahead.length) return;
        final ask = _ahead[i];
        final c = await clip(ask);
        if (_disposed) return;
        if (gen != _gen) continue;
        if (c != null || refused(ask.key)) {
          i++;
          fails = 0;
          continue;
        }
        if (++fails >= tries) {
          debugPrint('[TTS] reading ahead rests until the next sentence');
          return;
        }
        final wait = forkTtsAheadWait(fails - 1);
        debugPrint(
          '[TTS] reading ahead failed, asking again in ${wait.inSeconds}s',
        );
        final w = _wake = Completer<void>();
        await Future.any([_sleep(wait), w.future]);
        if (identical(_wake, w)) _wake = null;
      }
    } finally {
      _pumping = false;
    }
  }

  /// Lets go of every clip.
  void dispose() {
    _disposed = true;
    _ahead = const [];
    final w = _wake;
    _wake = null;
    if (w != null && !w.isCompleted) w.complete();
    for (final f in _clips.values) {
      unawaited(
        f.then((c) {
          if (c != null) drop(c);
        }),
      );
    }
    _clips.clear();
  }
}
