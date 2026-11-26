import 'dart:async';

import 'package:absorb/main.dart' show rootNavigatorKey;
import 'package:absorb/services/fork/fork_settings.dart';
import 'package:absorb/services/fork/unattended_listening.dart';
import 'package:flutter/material.dart';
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
  Completer<void>? pauseBlocked;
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
  Future<void> play() async {
    calls.add('play');
    playing(true);
  }

  @override
  Future<void> pause() async {
    expect(volume, 0);
    pausedPosition = position;
    calls.add('pause:$position');
    if (notifyBeforePauseWait) playing(false);
    if (pauseBlocked != null) await pauseBlocked!.future;
    if (throwOnPause) throw StateError('pause failed');
    playing(false);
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
  late bool oldNightOnly;
  late List<ForkAttentionCue> cues;

  setUp(() {
    oldMinutes = ForkSettings.unattendedMinutes;
    oldCheck = ForkSettings.stillListeningCheck;
    oldGuard = ForkSettings.unattendedEndGuard;
    oldNightOnly = ForkSettings.unattendedNightOnly;
    ForkSettings.unattendedNightOnly = true;
    ForkSettings.unattendedNightStart = 22 * 60;
    ForkSettings.unattendedNightEnd = 6 * 60;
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
    ForkSettings.unattendedNightOnly = oldNightOnly;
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

  test('an unanswered fade pauses where it is and asks', () async {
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
    expect(player.calls, ['volume:0.0', 'pause:800.0', 'volume:0.7']);
    expect(player.pausedPosition, 800);
    expect(player.isPlaying, isFalse);
    expect(fadeTimer.isActive, isFalse);
    expect(player.volume, 0.7);
    expect(attention.windingDown, isFalse);
    expect(cues.last, ForkAttentionCue.stopped);
  });

  test('restores pre-fade volume and does not ask when pause throws', () async {
    await windDown();
    player.position = 975;
    player.throwOnPause = true;
    cues.clear();
    await attention.checkForTesting();
    expect(player.calls, ['volume:0.0', 'pause:975.0', 'volume:0.7']);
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
      expect(player.pausedPosition, 975);
      expect(player.isPlaying, isTrue);
      expect(player.volume, 0);
      await attention.checkForTesting();
      expect(attention.windingDown, isFalse);
      expect(player.calls, ['volume:0.0', 'pause:975.0']);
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

  test('idle past the end-check point fades first, never a sudden stop', () async {
    // The phone case: idle ran out at 98.2% of a long book, 1.75x.
    player.totalDuration = 80623;
    player.speed = 1.75;
    player.position = 79197;
    now = now.add(const Duration(minutes: 10));
    await attention.checkForTesting();
    expect(attention.windingDown, isTrue);
    expect(player.calls, isEmpty);
    expect(player.isPlaying, isTrue);
  });

  test('right at the finish line it pauses at once, without seeking', () async {
    player.position = 975;
    now = now.add(const Duration(minutes: 10));
    await attention.checkForTesting();
    expect(player.calls, ['volume:0.0', 'pause:975.0', 'volume:0.7']);
    expect(cues, [ForkAttentionCue.stopped]);
  });

  test('during the day with Only at night on, nothing happens', () async {
    // The phone case was at 09:34.
    now = DateTime(2026, 11, 26, 9, 24);
    attention.touch();
    player.totalDuration = 80623;
    player.position = 79197;
    now = DateTime(2026, 11, 26, 9, 34, 32);
    await attention.checkForTesting();
    expect(attention.windingDown, isFalse);
    expect(player.calls, isEmpty);
    ForkSettings.unattendedNightOnly = false;
    await attention.checkForTesting();
    expect(attention.windingDown, isTrue);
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
    player.playing(true);
    await attention.checkForTesting();
    expect(attention.windingDown, isTrue);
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

  group('Are you there? prompt', () {
    Future<void> pauseAtFinish(WidgetTester tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        MaterialApp(navigatorKey: rootNavigatorKey, home: const SizedBox()),
      );
      player.position = 975;
      now = now.add(const Duration(minutes: 10));
      await attention.checkForTesting();
      expect(cues, [ForkAttentionCue.stopped]);
      player.calls.clear();
    }

    testWidgets('shows once, and Continue plays', (tester) async {
      await pauseAtFinish(tester);
      attention.askForTesting();
      attention.askForTesting();
      await tester.pumpAndSettle();
      expect(find.text('Are you there?'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Are you there?'), findsNothing);
      expect(player.calls, ['play']);
      // Asked and answered: it does not come back.
      attention.askForTesting();
      await tester.pumpAndSettle();
      expect(find.text('Are you there?'), findsNothing);
    });

    testWidgets('Not now leaves it paused', (tester) async {
      await pauseAtFinish(tester);
      attention.askForTesting();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.text('Are you there?'), findsNothing);
      expect(player.calls, isEmpty);
      expect(player.isPlaying, isFalse);
    });

    testWidgets('playing from elsewhere closes it', (tester) async {
      await pauseAtFinish(tester);
      attention.askForTesting();
      await tester.pumpAndSettle();
      player.playing(true);
      await tester.pumpAndSettle();
      expect(find.text('Are you there?'), findsNothing);
      expect(player.calls, isEmpty);
    });

    testWidgets('waits while off screen and asks on return', (tester) async {
      await pauseAtFinish(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      attention.askForTesting();
      await tester.pumpAndSettle();
      expect(find.text('Are you there?'), findsNothing);
      cues.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      attention.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(cues, [ForkAttentionCue.stopped]);
      attention.askForTesting();
      await tester.pumpAndSettle();
      expect(find.text('Are you there?'), findsOneWidget);
    });

    testWidgets('does not ask once another book is loaded', (tester) async {
      await pauseAtFinish(tester);
      player.currentItemId = 'other';
      attention.askForTesting();
      await tester.pumpAndSettle();
      expect(find.text('Are you there?'), findsNothing);
    });
  });
}
