import 'dart:async';

import 'package:absorb/services/fork/fork_settings.dart';
import 'package:absorb/services/fork/unattended_listening.dart';
import 'package:absorb/services/playback_history_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _Player extends ChangeNotifier implements ForkAttentionPlayer {
  @override
  bool isPlaying = true;
  @override
  String? currentItemId = 'book';
  @override
  String? currentEpisodeId;
  @override
  double position = 100;
  @override
  double totalDuration = 1000;
  @override
  double speed = 1.0;
  @override
  double volume = 0.7;
  bool throwOnPause = false;
  bool notifyBeforePauseWait = false;
  PlaybackEventType? seekLogAs;
  String? seekLogDetail;
  bool throwOnSeek = false;
  Completer<void>? pauseBlocked;
  final oldPersistence = Completer<void>();
  double? pausedPosition;
  final calls = <String>[];

  void playing(bool value) {
    isPlaying = value;
    notifyListeners();
  }

  @override
  Future<void> setVolume(double value) async {
    calls.add('volume:$value');
    volume = value;
  }

  @override
  Future<void> pause() async {
    pausedPosition = position;
    calls.add('pause:$position');
    if (notifyBeforePauseWait) playing(false);
    if (pauseBlocked != null) await pauseBlocked!.future;
    if (throwOnPause) throw StateError('pause failed');
    playing(false);
  }

  // A regression to waiting for rewind persistence must block before pause.
  Future<void> rewindAndSave(int seconds) async {
    calls.add('rewind:$seconds');
    await oldPersistence.future;
    position -= seconds;
  }

  @override
  Future<void> seekTo(
    Duration value, {
    PlaybackEventType logAs = PlaybackEventType.seek,
    String? logDetail,
  }) async {
    seekLogAs = logAs;
    seekLogDetail = logDetail;
    expect(isPlaying, isTrue);
    expect(volume, 0);
    calls.add('seek:${value.inMilliseconds / 1000.0}');
    if (throwOnSeek) throw StateError('seek failed');
    position = value.inMilliseconds / 1000.0;
  }
}

class _PeriodicTimer implements Timer {
  _PeriodicTimer(this.callback);
  final void Function(Timer) callback;
  bool _active = true;
  int _tick = 0;
  void fire() {
    if (!_active) return;
    _tick++;
    callback(this);
  }

  @override
  bool get isActive => _active;
  @override
  int get tick => _tick;

  @override
  void cancel() => _active = false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Player player;
  late ForkAttention attention;
  late DateTime now;
  late _PeriodicTimer fadeTimer;
  late bool sleepTimerActive;
  late int oldMinutes;
  late bool oldCheck;
  late bool oldGuard;
  late List<ForkAttentionCue> cues;

  setUp(() {
    oldMinutes = ForkSettings.unattendedMinutes;
    oldCheck = ForkSettings.stillListeningCheck;
    oldGuard = ForkSettings.unattendedEndGuard;
    ForkSettings.unattendedMinutes = 45;
    ForkSettings.stillListeningCheck = true;
    ForkSettings.unattendedEndGuard = true;
    player = _Player();
    cues = [];
    now = DateTime(2026);
    sleepTimerActive = false;
    attention = ForkAttention.forTesting(
      player: player,
      now: () => now,
      periodicTimer: (duration, callback) {
        expect(duration, const Duration(seconds: 1));
        return fadeTimer = _PeriodicTimer(callback);
      },
      sleepTimerActive: () => sleepTimerActive,
      cue: cues.add,
    );
  });

  tearDown(() {
    attention.disposeForTesting();
    player.dispose();
    ForkSettings.unattendedMinutes = oldMinutes;
    ForkSettings.stillListeningCheck = oldCheck;
    ForkSettings.unattendedEndGuard = oldGuard;
  });

  Future<void> windDown() async {
    attention.touch();
    now = now.add(const Duration(minutes: 45));
    player.position = 800;
    await attention.checkForTesting();
    expect(attention.windingDown, isTrue);
    await player.setVolume(0.2);
    player.calls.clear();
  }

  test('fade ticks stop without waiting for rewind persistence', () async {
    await windDown();
    for (var second = 1; second <= 60; second++) {
      now = now.add(const Duration(seconds: 1));
      fadeTimer.fire();
      await pumpEventQueue();
      if (second < 60) {
        expect(player.isPlaying, isTrue);
        expect(player.volume, closeTo(0.7 * (60 - second) / 60, 0.000001));
        player.calls.clear();
      }
    }
    expect(player.calls, [
      'volume:0.0',
      'seek:100.0',
      'pause:100.0',
      'volume:0.7',
    ]);
    expect(player.pausedPosition, 100);
    expect(player.oldPersistence.isCompleted, isFalse);
    expect(player.isPlaying, isFalse);
    expect(fadeTimer.isActive, isFalse);
    expect(player.volume, 0.7);
    expect(attention.windingDown, isFalse);
  });

  test('restores pre-fade volume even when pause throws', () async {
    await windDown();
    player.position = 975;
    player.throwOnPause = true;
    await attention.checkForTesting();
    expect(player.calls, [
      'volume:0.0',
      'seek:100.0',
      'pause:100.0',
      'volume:0.7',
    ]);
    expect(player.volume, 0.7);
  });

  test('restores pre-fade volume even when seek throws', () async {
    await windDown();
    player.position = 975;
    player.throwOnSeek = true;
    await attention.checkForTesting();
    expect(player.calls, [
      'volume:0.0',
      'seek:100.0',
      'pause:975.0',
      'volume:0.7',
    ]);
    expect(player.isPlaying, isFalse);
    expect(player.volume, 0.7);
    expect(cues, isNot(contains(ForkAttentionCue.stopped)));
  });

  test(
    'checks cannot start another wind-down while pause is persisting',
    () async {
      await windDown();
      player.position = 975;
      player.pauseBlocked = Completer<void>();
      final stopping = attention.checkForTesting();
      await pumpEventQueue();
      expect(player.pausedPosition, 100);
      expect(player.isPlaying, isTrue);
      expect(player.volume, 0);
      await attention.checkForTesting();
      expect(attention.windingDown, isFalse);
      expect(player.calls, ['volume:0.0', 'seek:100.0', 'pause:100.0']);
      player.pauseBlocked!.complete();
      await stopping;
      expect(player.volume, 0.7);
    },
  );

  test(
    'restores volume when pause notifies before persistence finishes',
    () async {
      await windDown();
      player.position = 975;
      player.notifyBeforePauseWait = true;
      player.pauseBlocked = Completer<void>();
      final stopping = attention.checkForTesting();
      await pumpEventQueue();
      expect(player.isPlaying, isFalse);
      expect(player.pauseBlocked!.isCompleted, isFalse);
      expect(player.volume, 0.7);
      player.notifyListeners();
      await attention.checkForTesting();
      player.pauseBlocked!.complete();
      await stopping;
      expect(player.calls.where((call) => call == 'volume:0.7'), hasLength(1));
    },
  );

  test('refreshes the touched position after a chapter seek settles', () async {
    attention.touch();
    player.totalDuration = 8000;
    player.position = 7700;
    now = now.add(const Duration(seconds: 5));
    await attention.checkForTesting();
    now = now.add(const Duration(minutes: 46));
    player.position = 7900;
    await attention.checkForTesting();
    expect(player.pausedPosition, 7700);
    expect(player.seekLogAs, PlaybackEventType.autoRewind);
    expect(player.seekLogDetail, 'nobody listening');
  });

  test('refreshes the same item even while paused at ten seconds', () async {
    attention.touch();
    player.playing(false);
    player.position = 500;
    now = now.add(const Duration(seconds: 10));
    await attention.checkForTesting();
    now = now.add(const Duration(minutes: 46));
    player.position = 975;
    player.playing(true);
    await attention.checkForTesting();
    expect(player.pausedPosition, 500);
  });

  test('a touch that starts another book remembers that book', () async {
    attention.touch();
    player.currentItemId = 'other';
    player.position = 500;
    now = now.add(const Duration(seconds: 5));
    await attention.checkForTesting();
    player.position = 975;
    now = now.add(const Duration(minutes: 46));
    await attention.checkForTesting();
    expect(player.pausedPosition, 500);
  });

  test('a touch before playback captures the newly playing item', () async {
    player.currentItemId = null;
    attention.touch();
    player.currentItemId = 'book';
    player.position = 500;
    now = now.add(const Duration(seconds: 5));
    await attention.checkForTesting();
    player.position = 975;
    now = now.add(const Duration(minutes: 46));
    await attention.checkForTesting();
    expect(player.pausedPosition, 500);
  });

  test('an active sleep timer suppresses the wind-down', () async {
    attention.touch();
    now = now.add(const Duration(minutes: 46));
    sleepTimerActive = true;
    await attention.checkForTesting();
    expect(attention.windingDown, isFalse);
    expect(player.calls, isEmpty);
  });

  test('pause and resume preserve idle time', () async {
    attention.touch();
    now = now.add(const Duration(minutes: 46));
    player.playing(false);
    player.position = 975;
    player.playing(true);
    await attention.checkForTesting();
    expect(player.calls, [
      'volume:0.0',
      'seek:100.0',
      'pause:100.0',
      'volume:0.7',
    ]);
  });

  test('without a rewind target it mutes, pauses and restores', () async {
    now = now.add(const Duration(minutes: 46));
    player.position = 975;
    await attention.checkForTesting();
    expect(player.calls, ['volume:0.0', 'pause:975.0', 'volume:0.7']);
  });

  test('touch during wind-down restores volume and ends it', () async {
    await windDown();
    attention.touch();
    expect(attention.windingDown, isFalse);
    expect(player.volume, 0.7);
    await attention.checkForTesting();
    expect(player.isPlaying, isTrue);
    expect(player.calls, ['volume:0.7']);
  });

  test('playback stopping ends wind-down and restores volume', () async {
    await windDown();
    player.playing(false);
    expect(attention.windingDown, isFalse);
    expect(player.volume, 0.7);
  });
}
