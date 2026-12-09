// Fork-owned: reads a section's sentences aloud one after another with a
// text to speech engine, saying which sentence and word is being heard so
// the reader can light it and keep the page on it. See FORK_NOTES.md.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'tts_engines.dart';

class ForkTtsSession extends ChangeNotifier {
  ForkTtsSession({
    required ForkTtsEngine engine,
    required this.onMark,
    required this.onSectionEnd,
    this.onError,
  }) : _engine = engine;

  ForkTtsEngine _engine;
  ForkTtsEngine get engine => _engine;

  /// Sentence [index] is being heard; [start] to [end] are the letters of
  /// the word, or -1 when the sentence has only just begun.
  final void Function(int index, int start, int end) onMark;

  /// Out of sentences: [load] the next section's and answer true, or false
  /// at the end of the book.
  final Future<bool> Function() onSectionEnd;

  final void Function(String message)? onError;

  List<String> _sentences = const [];
  int _index = 0;
  int _reached = 0;
  int _gen = 0;
  bool _playing = false;
  bool _waiting = false;
  bool _speaking = false;
  // The loop whose sentence [_speaking] is about: a loop cut while its
  // engine still waited must not clear it for the one reading now.
  int _speakingGen = -1;
  bool _held = false;
  bool _disposed = false;
  // The generation of the reading loop still going, or -1. A hold only
  // means something while that loop is waiting on the engine.
  int _aliveGen = -1;

  List<String> get sentences => _sentences;
  int get index => _index;

  /// Wants to be reading (the play button shows pause).
  bool get playing => _playing;

  /// Paused by the reader in the middle of a sentence. Still true when an
  /// engine that was held fails, so [onError] can tell a pause from reading.
  bool get held => _held;

  /// Reading, but nothing heard yet: the audio is on its way.
  bool get waiting => _waiting;

  /// The sentences to read and where to start.
  void load(List<String> sentences, int start) {
    _sentences = sentences;
    _index = sentences.isEmpty ? 0 : start.clamp(0, sentences.length - 1);
    _reached = 0;
  }

  void play() {
    if (_playing || _disposed) return;
    _playing = true;
    _notify();
    final held = _held && _aliveGen == _gen;
    _held = false;
    if (held) {
      unawaited(_engine.resume());
      return;
    }
    unawaited(_run());
  }

  Future<void> pause() async {
    if (!_playing) return;
    _playing = false;
    _waiting = false;
    _notify();
    if (_engine.canPause && _speaking) {
      _held = true;
      await _engine.pause();
    } else {
      _gen++;
      await _engine.stop();
    }
  }

  void toggle() => _playing ? unawaited(pause()) : play();

  /// Next or previous sentence, [by] of them.
  Future<void> skip(int by) => jumpTo(_index + by);

  Future<void> jumpTo(int i) async {
    if (_sentences.isEmpty) return;
    await _cut();
    _index = i.clamp(0, _sentences.length - 1);
    _reached = 0;
    onMark(_index, -1, -1);
    if (_playing) unawaited(_run());
  }

  /// Stops the sentence being read, still playing, until [jumpTo] says
  /// where to go on: nothing more is heard or marked meanwhile.
  Future<void> halt() => _cut();

  /// A new voice or speed: the sentence is read again from the word it was on.
  Future<void> swapEngine(ForkTtsEngine engine) async {
    await _cut();
    if (!identical(engine, _engine)) {
      final old = _engine;
      _engine = engine;
      unawaited(old.dispose());
    }
    if (_playing) unawaited(_run());
  }

  Future<void> restartSentence() => swapEngine(_engine);

  /// [engine] reads from the next sentence on, the one being heard left to
  /// finish: for a voice coming back that has the next one ready.
  void handOver(ForkTtsEngine engine) {
    final was = _next;
    _next = engine;
    if (was != null && !identical(was, engine)) unawaited(was.dispose());
  }

  ForkTtsEngine? _next;

  void _takeNext() {
    final n = _next;
    if (n == null) return;
    _next = null;
    if (identical(n, _engine)) return;
    final old = _engine;
    _engine = n;
    unawaited(old.dispose());
  }

  Future<void> _cut() async {
    _gen++;
    _held = false;
    _waiting = false;
    await _engine.stop();
  }

  Future<void> _run() async {
    final gen = ++_gen;
    _aliveGen = gen;
    try {
      await _loop(gen);
    } finally {
      if (_aliveGen == gen) {
        _aliveGen = -1;
        // Nothing is left to resume: a held sentence that ended some other
        // way (a sample played over it, a clip that failed) is read again.
        _held = false;
      }
    }
  }

  Future<void> _loop(int gen) async {
    while (gen == _gen && _playing && !_disposed) {
      if (_index >= _sentences.length) {
        _waiting = true;
        _notify();
        final more = await onSectionEnd();
        if (gen != _gen) return;
        _waiting = false;
        if (!more) {
          _playing = false;
          _notify();
          return;
        }
        continue;
      }
      final i = _index;
      final full = _sentences[i];
      final from = _reached.clamp(0, full.length);
      final text = full.substring(from);
      if (text.trim().isEmpty) {
        _index++;
        _reached = 0;
        continue;
      }
      if (from == 0) {
        _takeNext();
        onMark(i, -1, -1);
      }
      // Only a wait long enough to notice is shown: the phone's voice starts
      // at once, and a word flashing up each sentence would only distract.
      var heard = false;
      final slow = Timer(const Duration(milliseconds: 600), () {
        if (gen != _gen || heard || !_playing) return;
        _waiting = true;
        _notify();
      });
      bool ok;
      _speaking = true;
      _speakingGen = gen;
      try {
        ok = await _engine.speak(
          text,
          onWord: (a, b) {
            if (gen != _gen) return;
            heard = true;
            if (_waiting) {
              _waiting = false;
              _notify();
            }
            _reached = from + a;
            onMark(i, from + a, from + b);
          },
          upcoming: _sentences.skip(i + 1).take(kForkTtsReadAhead).toList(),
        );
      } on ForkTtsUnavailable catch (e) {
        if (gen != _gen) return;
        _playing = false;
        _waiting = false;
        _notify();
        onError?.call(e.message);
        return;
      } finally {
        if (_speakingGen == gen) _speaking = false;
        slow.cancel();
      }
      if (gen != _gen) return;
      if (_waiting) {
        _waiting = false;
        _notify();
      }
      if (!ok) {
        // Cut off by something else (a call, another app's audio).
        _playing = false;
        _notify();
        return;
      }
      _index = i + 1;
      _reached = 0;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _gen++;
    _playing = false;
    unawaited(_engine.dispose());
    final n = _next;
    _next = null;
    if (n != null && !identical(n, _engine)) unawaited(n.dispose());
    super.dispose();
  }
}
