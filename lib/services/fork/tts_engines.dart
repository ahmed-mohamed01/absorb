// Fork-owned: the two voices that can read an EPUB aloud. The phone's own
// text to speech (flutter_tts), which says where each word starts as it reads
// it, and BookOrbit's server voices, whose audio is fetched a sentence at a
// time, a few sentences ahead, with the word being heard placed by its share
// of the sentence's letters. See FORK_NOTES.md.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../../utils/app_platform.dart';
import '../api_service.dart';
import 'tts_settings.dart';

/// Called with the letters of the sentence being heard now: [start] to [end].
typedef ForkTtsWordCallback = void Function(int start, int end);

abstract class ForkTtsEngine {
  /// Reads [text] aloud. Completes true once it has all been read, false when
  /// [stop] cut it short. [upcoming] is what comes next, for an engine that
  /// fetches ahead.
  Future<bool> speak(
    String text, {
    required ForkTtsWordCallback onWord,
    List<String> upcoming = const [],
  });

  Future<void> stop();

  /// Whether [pause] holds the sentence where it is. Without it, a pause
  /// stops and the sentence is read again from the word it reached.
  bool get canPause;
  Future<void> pause();
  Future<void> resume();

  Future<void> setVoice(ForkTtsVoice? voice);
  Future<void> setSpeed(double speed);

  /// How much of the sentence goes by each second while it is heard, so the
  /// page can move the mark on between words; 0 when it isn't known.
  double get pace;
  Future<List<ForkTtsVoice>> voices();

  /// A short sample of [voice], over whatever was being read.
  Future<void> preview(ForkTtsVoice voice, String sample);

  Future<void> dispose();
}

/// The phone's own text to speech.
class ForkDeviceTts implements ForkTtsEngine {
  ForkDeviceTts() {
    _tts.setStartHandler(() => _started = true);
    _tts.setCompletionHandler(() => _finish(true));
    // The plugin answers stop() before it reports the cancel, so a cancel
    // can land after the next sentence was handed over. One that comes
    // before that sentence has started is the old one's, and is let go.
    _tts.setCancelHandler(() {
      if (_started) _finish(false);
    });
    _tts.setErrorHandler((msg) {
      debugPrint('[TTS] device error: $msg');
      _finish(false);
    });
    _tts.setProgressHandler((text, start, end, word) {
      final cb = _onWord;
      if (cb != null) cb(start, end);
    });
  }

  final FlutterTts _tts = FlutterTts();
  Completer<bool>? _done;
  ForkTtsWordCallback? _onWord;
  Future<void>? _ready;
  ForkTtsVoice? _voice;
  bool _started = false;

  Future<void> _setUp() => _ready ??= () async {
    await _tts.awaitSpeakCompletion(false);
    if (AppPlatform.isIOS) {
      await _tts.setSharedInstance(true);
      // The same session the book player sets up (no mixing), so its
      // Now Playing and lock screen controls keep working after.
      await _tts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playback,
        const [],
        IosTextToSpeechAudioMode.defaultMode,
      );
    }
  }();

  void _finish(bool ok) {
    final d = _done;
    _done = null;
    _onWord = null;
    if (d != null && !d.isCompleted) d.complete(ok);
  }

  @override
  Future<bool> speak(
    String text, {
    required ForkTtsWordCallback onWord,
    List<String> upcoming = const [],
  }) async {
    await _setUp();
    _finish(false);
    final done = _done = Completer<bool>();
    _onWord = onWord;
    _started = false;
    // Focus asks other apps to go quiet while the book is read.
    final r = await _tts.speak(text, focus: true);
    // 1 is "queued"; anything else means it never started.
    if (r != 1 && r != null && !done.isCompleted) {
      debugPrint('[TTS] device speak refused: $r');
      _finish(false);
    }
    return done.future;
  }

  @override
  Future<void> stop() async {
    _finish(false);
    await _tts.stop();
  }

  // The phone's voice says where each word starts, but not how fast.
  @override
  double get pace => 0;

  @override
  bool get canPause => false;

  @override
  Future<void> pause() => stop();

  @override
  Future<void> resume() async {}

  @override
  Future<void> setVoice(ForkTtsVoice? voice) async {
    await _setUp();
    _voice = voice;
    await _apply(voice);
  }

  Future<void> _apply(ForkTtsVoice? voice) async {
    if (voice == null) return;
    await _tts.setVoice({'name': voice.id, 'locale': voice.locale});
  }

  @override
  Future<void> setSpeed(double speed) async {
    await _setUp();
    // Android's plugin doubles what it is given (0.5 is normal); iOS takes
    // AVSpeechUtterance's 0..1, where 0.5 is normal too.
    await _tts.setSpeechRate(
      (speed * 0.5).clamp(0.05, AppPlatform.isIOS ? 1.0 : 2.0),
    );
  }

  @override
  Future<List<ForkTtsVoice>> voices() async {
    await _setUp();
    final raw = await _tts.getVoices;
    final out = <ForkTtsVoice>[];
    for (final v in (raw is List ? raw : const []).whereType<Map>()) {
      final name = '${v['name'] ?? ''}';
      if (name.isEmpty) continue;
      final quality = '${v['quality'] ?? ''}';
      out.add(
        ForkTtsVoice(
          id: name,
          label: name,
          locale: '${v['locale'] ?? ''}',
          detail: [
            if (v['gender'] != null && '${v['gender']}' != 'unspecified')
              '${v['gender']}',
            if (quality.isNotEmpty &&
                quality != 'default' &&
                quality != 'normal')
              quality,
          ].join(' · '),
        ),
      );
    }
    return out;
  }

  @override
  Future<void> preview(ForkTtsVoice voice, String sample) async {
    await stop();
    await _setUp();
    await _apply(voice);
    await _tts.speak(sample, focus: true);
    // A voice takes hold when a sentence is handed over, so the book's own
    // goes back now and the sample keeps the one it was given.
    await _apply(_voice);
  }

  @override
  Future<void> dispose() async {
    _finish(false);
    _onWord = null;
    try {
      await _tts.stop();
    } catch (_) {}
  }
}

/// BookOrbit's voices, one sentence of audio at a time.
class ForkServerTts implements ForkTtsEngine {
  ForkServerTts(this._api);

  final BookOrbitApiService _api;
  final AudioPlayer _player = AudioPlayer();
  ForkTtsVoice? _voice;
  double _speed = 1.0;
  final Map<String, Future<File?>> _clips = {};
  final List<String> _order = [];
  Completer<bool>? _done;
  StreamSubscription<Duration>? _posSub;
  // One for the engine: the player keeps each such stream's timer until it is
  // disposed, and the timer only runs while a clip plays.
  late final Stream<Duration> _ticks = _player.createPositionStream(
    minPeriod: kForkTtsWordTick,
    maxPeriod: kForkTtsWordTick,
  );
  StreamSubscription<PlayerState>? _stateSub;
  Directory? _dir;
  int _n = 0;
  bool _paused = false;
  bool _disposed = false;

  String _key(String text) =>
      '${_voice?.providerId}|${_voice?.id}|$_speed|$text';

  /// Each engine keeps its clips in a folder of its own. Clips left by an
  /// app that was closed mid-sentence are swept the first time one is made.
  Future<Directory> _folder() async {
    var d = _dir;
    if (d == null) {
      final root = Directory(
        '${(await getTemporaryDirectory()).path}/fork_tts',
      );
      await _sweep(root);
      d = _dir = Directory(
        '${root.path}/${DateTime.now().microsecondsSinceEpoch}',
      );
    }
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static bool _swept = false;

  static Future<void> _sweep(Directory root) async {
    if (_swept) return;
    _swept = true;
    try {
      if (!await root.exists()) return;
      final old = DateTime.now().subtract(const Duration(hours: 1));
      await for (final e in root.list()) {
        if ((await e.stat()).modified.isBefore(old))
          await e.delete(recursive: true);
      }
    } catch (e) {
      debugPrint('[TTS] old clips not swept: $e');
    }
  }

  Future<File?> _clip(String text) {
    final key = _key(text);
    final had = _clips[key];
    if (had != null) return had;
    final f = _fetch(text);
    _clips[key] = f;
    _order.add(key);
    // A clip the server would not read is asked for again next time.
    unawaited(
      f.then((file) {
        if (file == null && identical(_clips[key], f)) {
          _clips.remove(key);
          _order.remove(key);
        }
      }),
    );
    while (_order.length > 8) {
      final old = _clips.remove(_order.removeAt(0));
      unawaited(
        old?.then((f) async {
          try {
            await f?.delete();
          } catch (_) {}
        }),
      );
    }
    return f;
  }

  /// Whether the server reads [text] now. Its clip is kept, so the sentence
  /// it was asked for plays at once when it comes.
  Future<bool> ready(String text) async => await _clip(text) != null;

  Future<File?> _fetch(String text) async {
    final v = _voice;
    final pid = v?.providerId;
    if (pid == null) return null;
    try {
      final bytes = await _api.forkTtsSynthesize(
        text,
        providerId: pid,
        voiceId: v!.id,
        speed: _speed,
      );
      if (bytes == null || _disposed) return null;
      final f = File(
        '${(await _folder()).path}/${DateTime.now().microsecondsSinceEpoch}_${_n++}.mp3',
      );
      await f.writeAsBytes(bytes, flush: true);
      if (_disposed) {
        await f.delete().catchError((_) => f);
        return null;
      }
      return f;
    } catch (e) {
      debugPrint('[TTS] server clip failed: $e');
      return null;
    }
  }

  void _finish(bool ok) {
    _posSub?.cancel();
    _posSub = null;
    _stateSub?.cancel();
    _stateSub = null;
    final d = _done;
    _done = null;
    if (d != null && !d.isCompleted) d.complete(ok);
  }

  @override
  Future<bool> speak(
    String text, {
    required ForkTtsWordCallback onWord,
    List<String> upcoming = const [],
  }) async {
    _finish(false);
    final done = _done = Completer<bool>();
    for (final next in upcoming.take(3)) {
      unawaited(_clip(next));
    }
    // A request that fails once (a blip on the phone's connection, the
    // server busy) is asked again before the phone's voice takes over.
    final file = await forkTtsRetry(
      () => _clip(text),
      gaveUp: () => done.isCompleted,
    );
    if (done.isCompleted) return done.future;
    if (file == null) {
      _finish(false);
      throw const ForkTtsUnavailable('The server did not read that sentence.');
    }
    final Duration? length;
    try {
      length = await _player.setFilePath(file.path);
    } catch (e) {
      debugPrint('[TTS] clip would not play: $e');
      _finish(false);
      throw const ForkTtsUnavailable('That audio would not play.');
    }
    if (done.isCompleted) return done.future;
    final words = forkWordSpans(text);
    final total = length?.inMilliseconds ?? 0;
    _pace = total > 0 ? 1000 / total : 0;
    var last = -1;
    _posSub = _ticks.listen((p) {
      if (total <= 0 || words.isEmpty) return;
      final i = forkWordAt(words, text.length, p.inMilliseconds / total);
      if (i != last) {
        last = i;
        onWord(words[i].$1, words[i].$2);
      }
    });
    _stateSub = _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) _finish(true);
    });
    if (!_paused) unawaited(_player.play());
    return done.future;
  }

  @override
  Future<void> stop() async {
    _paused = false;
    _finish(false);
    await _player.stop();
  }

  // The clip being heard is placed by its share of the letters, so the
  // mark moving on by its length is where the next tick will put it.
  double _pace = 0;
  @override
  double get pace => _player.playing ? _pace : 0;

  @override
  bool get canPause => true;

  @override
  Future<void> pause() async {
    _paused = true;
    await _player.pause();
  }

  @override
  Future<void> resume() async {
    _paused = false;
    if (_done != null && _player.processingState == ProcessingState.ready) {
      unawaited(_player.play());
    }
  }

  @override
  Future<void> setVoice(ForkTtsVoice? voice) async => _voice = voice;

  @override
  Future<void> setSpeed(double speed) async => _speed = speed;

  @override
  Future<List<ForkTtsVoice>> voices() => _api.forkTtsVoices();

  @override
  Future<void> preview(ForkTtsVoice voice, String sample) async {
    final was = _voice;
    _voice = voice;
    try {
      final f = await _fetch(sample);
      if (f == null) return;
      await stop();
      await _player.setFilePath(f.path);
      unawaited(_player.play());
    } finally {
      _voice = was;
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _finish(false);
    await _player.dispose();
    try {
      final d = _dir;
      if (d != null && await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }
}

/// The engine could not read; the message says why.
class ForkTtsUnavailable implements Exception {
  const ForkTtsUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// How often a server voice's place is checked while it speaks. The player's
/// own position stream ticks every half second, slower than a word at speed,
/// so the highlight jumped words at a time.
const kForkTtsWordTick = Duration(milliseconds: 30);

/// How often BookOrbit is asked again while the phone's voice stands in.
const kForkTtsServerRecheck = Duration(seconds: 30);

/// The waits before each try again of a BookOrbit clip that failed.
const kForkTtsRetryDelays = [Duration(seconds: 1), Duration(seconds: 3)];

/// [attempt]'s answer, tried again after each of [delays] while it is null,
/// until [gaveUp] says nobody is waiting for it any more.
Future<T?> forkTtsRetry<T>(
  Future<T?> Function() attempt, {
  List<Duration> delays = kForkTtsRetryDelays,
  bool Function()? gaveUp,
}) async {
  var r = await attempt();
  for (final d in delays) {
    if (r != null || (gaveUp?.call() ?? false)) return r;
    debugPrint(
      '[TTS] the server did not answer, asking again in ${d.inSeconds}s',
    );
    await Future<void>.delayed(d);
    if (gaveUp?.call() ?? false) return r;
    r = await attempt();
  }
  return r;
}

/// Each word of [text] as its letters, start to end.
List<(int, int)> forkWordSpans(String text) => [
  for (final m in RegExp(r'\S+').allMatches(text)) (m.start, m.end),
];

/// The word being heard [frac] of the way through a sentence [length]
/// letters long, its words placed by their share of the letters.
int forkWordAt(List<(int, int)> words, int length, double frac) {
  if (words.isEmpty) return 0;
  final at = (frac.clamp(0.0, 1.0) * length).floor();
  for (var i = 0; i < words.length; i++) {
    final next = i + 1 < words.length ? words[i + 1].$1 : length + 1;
    if (at < next) return i;
  }
  return words.length - 1;
}

/// An engine of [kind], ready to read with [choice]. A server engine with no
/// voice chosen yet takes the account's BookOrbit voice, or the first one.
/// Falls back to the phone's own voices when the server has none to give;
/// the choice that comes back says which engine it is.
///
/// [serverSpeed] lets the account's BookOrbit speed stand in for a speed
/// nobody set here.
Future<(ForkTtsEngine, ForkTtsChoice)> forkTtsPrepare(
  ForkTtsChoice choice,
  ApiService? api, {
  bool serverSpeed = false,
}) async {
  if (choice.engine == ForkTtsEngineKind.server && api is BookOrbitApiService) {
    var voice = choice.voice;
    var speed = choice.speed;
    if (voice?.providerId == null) {
      try {
        final (voices, prefs) = await (
          api.forkTtsVoices(),
          api.forkTtsPreferences(),
        ).wait;
        voice =
            voices
                .where(
                  (v) =>
                      v.id == prefs?['voiceId'] &&
                      v.providerId == '${prefs?['providerId']}',
                )
                .firstOrNull ??
            voices.firstOrNull;
        final s = prefs?['speed'];
        if (s is num && serverSpeed)
          speed = ForkTtsSettings.clampSpeed(s.toDouble());
      } catch (e) {
        debugPrint('[TTS] server voices not read: $e');
      }
    }
    if (voice?.providerId != null) {
      final engine = ForkServerTts(api);
      final c = ForkTtsChoice(
        engine: ForkTtsEngineKind.server,
        voice: voice,
        speed: speed,
      );
      await engine.setVoice(c.voice);
      await engine.setSpeed(c.speed);
      return (engine as ForkTtsEngine, c);
    }
    debugPrint('[TTS] the server has no voices - reading with the phone');
    choice = await forkTtsDeviceChoice(choice.speed);
  }
  final engine = ForkDeviceTts();
  final c = ForkTtsChoice(
    engine: ForkTtsEngineKind.device,
    voice: choice.voice,
    speed: choice.speed,
  );
  await engine.setVoice(c.voice);
  await engine.setSpeed(c.speed);
  return (engine as ForkTtsEngine, c);
}

/// The phone's own voice as the default has it, at [speed]: what a server
/// voice falls back to.
Future<ForkTtsChoice> forkTtsDeviceChoice(double speed) async => ForkTtsChoice(
  engine: ForkTtsEngineKind.device,
  voice: await ForkTtsSettings.defaultVoice(ForkTtsEngineKind.device),
  speed: speed,
);
