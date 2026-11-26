// Fork-owned: notices listening nobody is attending, someone asleep or the
// headset left on the table while it plays on. Two parts, each a switch on the
// Fork settings page:
//
// - Still listening?: after a set time with no touch in the app and no press
//   of a player control (notification, lock screen, headset, car), a chime
//   and a one-minute fade. A tap, a shake or a headset press carries on;
//   otherwise playback pauses where it is and the app asks "Are you there?"
//   with a Continue button.
// - Only at night (on by default): both of these run only in the set night
//   hours, 22:00 to 06:00 unless changed.
// - Don't finish while away: with nobody there near the end of a book, the
//   same fade and pause come after 10 min, and never later than just short of
//   the finish, so it is never finished unheard.
//   Unheard finishes, each reopened in the morning, are what filled BookOrbit
//   with repeated finished reads.
//
// Hooks: the player handler's controls call touch() and stillHere(); the app
// builder wraps every route in forkAttentionBuilder; main() calls start().
// See FORK_NOTES.md.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:sensors_plus/sensors_plus.dart';
import 'package:vibration/vibration.dart';

import '../../main.dart' show rootNavigatorKey;
import '../../widgets/overlay_toast.dart';
import '../audio_player_service.dart';
import '../sleep_timer_service.dart';
import 'fork_settings.dart';
import 'unattended_policy.dart';

/// Wraps the app so any touch on screen counts as someone being there.
Widget forkAttentionBuilder(BuildContext context, Widget? child) => Listener(
  behavior: HitTestBehavior.translucent,
  onPointerDown: (_) => ForkAttention.instance.touch(),
  child: child ?? const SizedBox.shrink(),
);

/// Player operations used by unattended listening. Positions are in seconds.
abstract interface class ForkAttentionPlayer {
  bool get isPlaying;
  String? get currentItemId;
  String? get currentEpisodeId;
  double get position;
  double get totalDuration;
  double get speed;
  double get volume;
  Future<void> setVolume(double value);
  Future<void> play();
  Future<void> pause();
  void addListener(VoidCallback listener);
  void removeListener(VoidCallback listener);
}

class _AudioAttentionPlayer implements ForkAttentionPlayer {
  final _service = AudioPlayerService();
  @override
  bool get isPlaying => _service.isPlaying;
  @override
  String? get currentItemId => _service.currentItemId;
  @override
  String? get currentEpisodeId => _service.currentEpisodeId;
  @override
  double get position => _service.position.inMilliseconds / 1000.0;
  @override
  double get totalDuration => _service.totalDuration;
  @override
  double get speed => _service.speed;
  @override
  double get volume => _service.volume;
  @override
  Future<void> setVolume(double value) => _service.setVolume(value);
  @override
  Future<void> play() => _service.play(fromUi: true);
  @override
  Future<void> pause() => _service.pause();
  @override
  void addListener(VoidCallback listener) => _service.addListener(listener);
  @override
  void removeListener(VoidCallback listener) =>
      _service.removeListener(listener);
}

enum ForkAttentionCue { windDown, carryOn, stopped }

class ForkAttention with WidgetsBindingObserver {
  ForkAttention._()
    : _player = _AudioAttentionPlayer(),
      _now = DateTime.now,
      _periodicTimer = Timer.periodic,
      _sleepTimerActive = (() => SleepTimerService().isActive) {
    _cue = _playCue;
    _touchedAt = _now();
  }

  @visibleForTesting
  ForkAttention.forTesting({
    required ForkAttentionPlayer player,
    required DateTime Function() now,
    required Timer Function(Duration, void Function(Timer)) periodicTimer,
    required bool Function() sleepTimerActive,
    required void Function(ForkAttentionCue) cue,
  }) : _player = player,
       _now = now,
       _periodicTimer = periodicTimer,
       _sleepTimerActive = sleepTimerActive {
    _cue = cue;
    _touchedAt = _now();
    _player.addListener(_onPlayerChanged);
  }

  @visibleForTesting
  Future<void> checkForTesting() => _check();

  /// Runs the real "Are you there?" cue, which tests otherwise replace.
  @visibleForTesting
  void askForTesting() => _askAreYouThere();

  @visibleForTesting
  void disposeForTesting() {
    _endWindDown(restoreVolume: true);
    _player.removeListener(_onPlayerChanged);
  }

  static final instance = ForkAttention._();

  static const _tick = Duration(seconds: 5);

  final ForkAttentionPlayer _player;
  final DateTime Function() _now;
  final Timer Function(Duration, void Function(Timer)) _periodicTimer;
  final bool Function() _sleepTimerActive;
  late final void Function(ForkAttentionCue) _cue;
  bool _stopping = false;
  double? _stopRestoreVolume;
  Future<void>? _stopVolumeRestore;
  double get _position => _player.position;
  bool _started = false;

  late DateTime _touchedAt;

  // The wind-down of a "Still listening?" check.
  Timer? _windDown;
  DateTime? _windDownStarted;
  double _volumeBefore = 1.0;
  StreamSubscription? _shakeSub;
  DateTime _lastShake = DateTime(2000);

  // The item of the last unattended pause, asked about once the app is
  // looked at, and the open "Are you there?" prompt.
  String? _stopped;
  bool _promptOpen = false;
  BuildContext? _promptContext;

  bool get windingDown => _windDownStarted != null;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _player.addListener(_onPlayerChanged);
    _periodicTimer(_tick, (_) => _check());
  }

  /// Someone is there: remember when.
  void touch() {
    _touchedAt = _now();
    if (windingDown) _carryOn();
  }

  /// A single headset or remote press. During a wind-down it only says
  /// "still here" (returns true, the press is used up); otherwise it counts as
  /// a touch and goes on to play or pause as usual.
  bool stillHere() {
    final was = windingDown;
    touch();
    return was;
  }

  void _onPlayerChanged() {
    final playing = _player.isPlaying;
    if (_stopping && !playing) unawaited(_restoreStopVolume());
    if (!playing && windingDown) _endWindDown(restoreVolume: true);
    // Playing again from anywhere answers the question.
    if (playing && !_stopping) {
      _stopped = null;
      _closePrompt();
    }
  }

  Future<void> _check() async {
    if (_stopping) return;
    final playing = _player.isPlaying;
    if (!playing) return;
    final action = unattendedAction(
      playing: playing,
      isBook: _player.currentEpisodeId == null,
      idle: _now().difference(_touchedAt),
      limit: Duration(minutes: ForkSettings.unattendedMinutes),
      checkOn: ForkSettings.stillListeningCheck,
      endGuardOn: ForkSettings.unattendedEndGuard,
      sleepTimerOn: _sleepTimerActive(),
      windingDown: windingDown,
      position: _position,
      duration: _player.totalDuration,
      speed: _player.speed,
      inHours:
          !ForkSettings.unattendedNightOnly ||
          unattendedInHours(
            now: _now(),
            startMinute: ForkSettings.unattendedNightStart,
            endMinute: ForkSettings.unattendedNightEnd,
          ),
    );
    switch (action) {
      case UnattendedAction.none:
        break;
      case UnattendedAction.check:
        _beginWindDown();
      case UnattendedAction.stopBeforeEnd:
        debugPrint(
          '[Unattended] Nobody there near the end - stopping before it',
        );
        await _stop();
    }
  }

  void _beginWindDown() {
    if (_stopping || windingDown) return;
    debugPrint(
      '[Unattended] No touch for ${_now().difference(_touchedAt).inMinutes} min - asking if still listening',
    );
    _windDownStarted = _now();
    _volumeBefore = _player.volume;
    _windDown = _periodicTimer(const Duration(seconds: 1), (_) => _fadeStep());
    _cue(ForkAttentionCue.windDown);
  }

  void _playCue(ForkAttentionCue cue) {
    switch (cue) {
      case ForkAttentionCue.carryOn:
        unawaited(_buzz(const [0, 60]));
        return;
      case ForkAttentionCue.stopped:
        _askAreYouThere();
        return;
      case ForkAttentionCue.windDown:
        break;
    }
    unawaited(_chime());
    unawaited(_buzz(const [0, 120, 80, 120]));
    unawaited(_listenForShake());
    _toast(
      'Still listening? Tap or shake to keep going',
      Icons.bedtime_outlined,
    );
  }

  void _fadeStep() {
    final started = _windDownStarted;
    if (started == null) return;
    final left = forkStillListeningWindDown - _now().difference(started);
    if (left <= Duration.zero) {
      unawaited(_stop());
      return;
    }
    final fraction =
        left.inMilliseconds / forkStillListeningWindDown.inMilliseconds;
    unawaited(_player.setVolume((_volumeBefore * fraction).clamp(0.0, 1.0)));
  }

  void _carryOn() {
    debugPrint('[Unattended] Still listening - carrying on');
    _endWindDown(restoreVolume: true);
    _cue(ForkAttentionCue.carryOn);
  }

  void _endWindDown({required bool restoreVolume}) {
    _windDown?.cancel();
    _windDown = null;
    _windDownStarted = null;
    _shakeSub?.cancel();
    _shakeSub = null;
    if (restoreVolume) unawaited(_player.setVolume(_volumeBefore));
  }

  // Claim the restore before calling the player: setVolume may notify too.
  Future<void> _restoreStopVolume() {
    final volume = _stopRestoreVolume;
    if (volume == null) return _stopVolumeRestore ?? Future<void>.value();
    _stopRestoreVolume = null;
    return _stopVolumeRestore = _setStopVolume(volume);
  }

  Future<void> _setStopVolume(double volume) async {
    try {
      await _player.setVolume(volume);
    } catch (e) {
      debugPrint('[Unattended] Volume error: $e');
    }
  }

  /// Pauses playback where it is, to be picked up from the prompt.
  Future<void> _stop() async {
    if (_stopping) return;
    _stopping = true;
    _stopVolumeRestore = null;
    _stopRestoreVolume = windingDown ? _volumeBefore : _player.volume;
    try {
      _endWindDown(restoreVolume: false);
      _stopped = null;
      final item = _player.currentItemId;
      await _setStopVolume(0);
      try {
        await _player.pause();
      } catch (e) {
        debugPrint('[Unattended] Pause error: $e');
        return;
      }
      if (item == null) return;
      _stopped = item;
      debugPrint(
        '[Unattended] Paused at ${_position.toStringAsFixed(0)}s - asking if anyone is there',
      );
      _cue(ForkAttentionCue.stopped);
    } catch (e) {
      debugPrint('[Unattended] Stop error: $e');
    } finally {
      await _restoreStopVolume();
      _stopVolumeRestore = null;
      _stopping = false;
    }
  }

  /// Asks "Are you there?" once the app is on screen, with Continue to play.
  void _askAreYouThere() {
    final item = _stopped;
    final ctx = rootNavigatorKey.currentContext;
    if (item == null || ctx == null || !_onScreen || _promptOpen) {
      return;
    }
    _stopped = null;
    if (_player.isPlaying || _player.currentItemId != item) return;
    _promptOpen = true;
    showDialog<bool>(
      context: ctx,
      builder: (dCtx) {
        _promptContext = dCtx;
        return AlertDialog(
          icon: const Icon(Icons.bedtime_outlined),
          title: const Text('Are you there?'),
          content: const Text(
            'Paused because nothing was touched for a while.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Continue'),
            ),
          ],
        );
      },
    ).then((go) {
      _promptOpen = false;
      _promptContext = null;
      if (go == true && _player.currentItemId == item && !_player.isPlaying) {
        unawaited(_player.play());
      }
    });
  }

  void _closePrompt() {
    final ctx = _promptContext;
    if (!_promptOpen || ctx == null || !ctx.mounted) return;
    Navigator.pop(ctx, false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _cue(ForkAttentionCue.stopped);
  }

  static bool get _onScreen =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  static void _toast(String text, IconData icon) {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null || !_onScreen) return;
    showOverlayToast(ctx, text, icon: icon);
  }

  Future<void> _listenForShake() async {
    final threshold = PlayerSettings.shakeThresholdFor(
      await PlayerSettings.getShakeSensitivity(),
    );
    if (!windingDown) return;
    _shakeSub =
        userAccelerometerEventStream(
          samplingPeriod: const Duration(milliseconds: 100),
        ).listen(
          (e) {
            if (sqrt(e.x * e.x + e.y * e.y + e.z * e.z) <= threshold) return;
            final now = _now();
            if (now.difference(_lastShake) < const Duration(seconds: 2)) return;
            _lastShake = now;
            touch();
          },
          onError: (Object e) =>
              debugPrint('[Unattended] Accelerometer error: $e'),
        );
  }

  Future<void> _chime() async {
    final chime = ja.AudioPlayer();
    try {
      await chime.setVolume(await PlayerSettings.getSleepChimeVolume());
      await chime.setAsset('assets/audio/bell.mp3');
      await chime.play();
    } catch (e) {
      debugPrint('[Unattended] Chime error: $e');
    } finally {
      await chime.dispose();
    }
  }

  static Future<void> _buzz(List<int> pattern) async {
    try {
      if (await Vibration.hasVibrator())
        await Vibration.vibrate(pattern: pattern);
    } catch (_) {}
  }
}
