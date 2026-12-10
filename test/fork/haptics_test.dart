import 'package:absorb/services/fork/haptics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final played = <Map<Object?, Object?>>[];
  setUp(() {
    played.clear();
    ForkHaptics.debugReset();
    ForkHaptics.taps = true;
    ForkHaptics.enabled = true;
    ForkHaptics.level = ForkHapticLevel.standard;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.absorb.fork_haptics'),
          (call) async {
            played.add(call.arguments as Map<Object?, Object?>);
            return null;
          },
        );
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test("Flutter's haptic types map to the actions the engine plays", () {
    expect(
      ForkHaptics.kindOfFlutterType('HapticFeedbackType.selectionClick'),
      ForkHapticKind.segmentTick,
    );
    expect(
      ForkHaptics.kindOfFlutterType('HapticFeedbackType.lightImpact'),
      ForkHapticKind.click,
    );
    expect(
      ForkHaptics.kindOfFlutterType('HapticFeedbackType.mediumImpact'),
      ForkHapticKind.keyboardTap,
    );
    expect(ForkHaptics.kindOfFlutterType(null), ForkHapticKind.longPress);
  });

  test('off drops every haptic, the fork\'s and Flutter\'s', () async {
    ForkHaptics.enabled = false;
    ForkHaptics.toggle(true);
    await Future<void>.delayed(Duration.zero);
    expect(played, isEmpty);
    expect(
      ForkHaptics.passFlutterHaptic('HapticFeedbackType.lightImpact'),
      isFalse,
    );
  });

  test('on Android, Flutter\'s haptics play here as the same action', () async {
    expect(
      ForkHaptics.passFlutterHaptic('HapticFeedbackType.lightImpact'),
      isFalse,
    );
    await Future<void>.delayed(Duration.zero);
    expect(played, [
      {'kind': 'click', 'level': 'standard'},
    ]);
  });

  test('off Android, the fork\'s own haptics pass the engine gate', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    // Stands in for the app binding's messenger, which asks the gate on
    // every HapticFeedback message while play() is still running.
    final passed = <bool>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        passed.add(ForkHaptics.passFlutterHaptic(call.arguments as String?));
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    ForkHaptics.toggle(true);
    await Future<void>.delayed(Duration.zero);
    expect(passed, [true]);
  });

  test('off Android, Flutter\'s haptics go on as they are', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(
      ForkHaptics.passFlutterHaptic('HapticFeedbackType.lightImpact'),
      isTrue,
    );
  });

  test('light plays Flutter\'s haptics here, at that level', () async {
    ForkHaptics.level = ForkHapticLevel.light;
    expect(
      ForkHaptics.passFlutterHaptic('HapticFeedbackType.selectionClick'),
      isFalse,
    );
    await Future<void>.delayed(Duration.zero);
    expect(played, [
      {'kind': 'segmentTick', 'level': 'light'},
    ]);
  });

  test('fork haptics name their action', () async {
    ForkHaptics.toggle(false);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    ForkHaptics.threshold();
    await Future<void>.delayed(Duration.zero);
    expect(played.map((p) => p['kind']), ['toggleOff', 'threshold']);
  });

  test('a tap\'s press gives way to the switch it flipped', () async {
    ForkHaptics.tap();
    ForkHaptics.toggle(true);
    await Future<void>.delayed(Duration.zero);
    expect(played.map((p) => p['kind']), ['toggleOn']);
  });

  test('a tap with nothing more specific plays its press once', () async {
    ForkHaptics.tap();
    ForkHaptics.tap();
    await Future<void>.delayed(Duration.zero);
    expect(played.map((p) => p['kind']), ['click']);
  });

  test('one gesture plays one haptic', () async {
    ForkHaptics.segmentTick();
    expect(
      ForkHaptics.passFlutterHaptic('HapticFeedbackType.selectionClick'),
      isFalse,
    );
    await Future<void>.delayed(Duration.zero);
    expect(played.map((p) => p['kind']), ['segmentTick']);
  });

  group('swipe threshold', () {
    Future<List<Object?>> kinds(void Function(ForkSwipeThreshold) swipe) async {
      final t = ForkSwipeThreshold();
      swipe(t);
      await Future<void>.delayed(Duration.zero);
      return played.map((p) => p['kind']).toList();
    }

    test('plays on crossing, not again on letting go', () async {
      expect(
        await kinds((t) {
          t.update(false);
          t.update(true);
          t.update(true);
          t.release(true);
        }),
        ['threshold'],
      );
    });

    test('plays the deactivate going back under', () async {
      final t = ForkSwipeThreshold();
      t.update(true);
      ForkHaptics.debugReset();
      t.update(false);
      t.release(false);
      await Future<void>.delayed(Duration.zero);
      expect(played.map((p) => p['kind']), ['threshold', 'thresholdOff']);
    });

    test('a flick that acts uncrossed plays on letting go', () async {
      expect(await kinds((t) => t.release(true)), ['threshold']);
    });

    test('a swipe that does not act stays quiet', () async {
      expect(await kinds((t) => t.release(false)), isEmpty);
    });
  });

  test('taps off silences taps only', () async {
    ForkHaptics.taps = false;
    ForkHaptics.tap();
    ForkHaptics.toggle(true);
    await Future<void>.delayed(Duration.zero);
    expect(played.map((p) => p['kind']), ['toggleOn']);
  });
}
