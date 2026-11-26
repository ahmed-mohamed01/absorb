import 'package:absorb/services/fork/unattended_policy.dart';
import 'package:flutter_test/flutter_test.dart';

UnattendedAction _act({
  bool playing = true,
  bool isBook = true,
  int idleMin = 50,
  bool checkOn = true,
  bool endGuardOn = true,
  bool sleepTimerOn = false,
  bool windingDown = false,
  double position = 1000,
  double duration = 36000,
  double speed = 1.0,
  bool inHours = true,
}) => unattendedAction(
  inHours: inHours,
  playing: playing,
  isBook: isBook,
  idle: Duration(minutes: idleMin),
  limit: const Duration(minutes: 45),
  checkOn: checkOn,
  endGuardOn: endGuardOn,
  sleepTimerOn: sleepTimerOn,
  windingDown: windingDown,
  position: position,
  duration: duration,
  speed: speed,
);

void main() {
  group('unattendedAction', () {
    test('asks after the limit with no touch', () {
      expect(_act(), UnattendedAction.check);
      expect(_act(idleMin: 44), UnattendedAction.none);
      expect(_act(playing: false), UnattendedAction.none);
    });

    test('outside the hours nothing starts, but a wind-down finishes', () {
      expect(_act(inHours: false), UnattendedAction.none);
      expect(
        _act(inHours: false, idleMin: 10, position: 35000),
        UnattendedAction.none,
      );
      expect(
        _act(inHours: false, windingDown: true, position: 35270),
        UnattendedAction.stopBeforeEnd,
      );
    });

    test(
      'leaves a sleep timer someone set to do its job, and does not ask twice',
      () {
        expect(_act(sleepTimerOn: true), UnattendedAction.none);
        expect(_act(windingDown: true), UnattendedAction.none);
        expect(_act(checkOn: false), UnattendedAction.none);
      },
    );

    test(
      'pauses just short of the end of a book nobody is hearing, before BookOrbit would finish it',
      () {
        // 98% of 36000 s is 35280 s; the pause lands 15 s of listening short.
        expect(unattendedPauseAt(duration: 36000), 35265);
        expect(unattendedPauseAt(duration: 36000, speed: 2), 35250);
        expect(_act(position: 35265), UnattendedAction.stopBeforeEnd);
        // Even with a sleep timer running or mid wind-down: the end comes first.
        expect(
          _act(position: 35270, sleepTimerOn: true),
          UnattendedAction.stopBeforeEnd,
        );
        expect(
          _act(position: 35270, windingDown: true),
          UnattendedAction.stopBeforeEnd,
        );
      },
    );

    test('near the end, fades first after ten minutes, however late', () {
      // 96% of 36000 s is 34560 s.
      expect(_act(idleMin: 10, position: 34600), UnattendedAction.check);
      // Past 97% it still fades before pausing (it used to stop at once).
      expect(_act(idleMin: 10, position: 35000), UnattendedAction.check);
      expect(_act(idleMin: 10, position: 35260), UnattendedAction.check);
      // Already past the finish (someone was there for it): fade as usual.
      expect(_act(idleMin: 10, position: 35400), UnattendedAction.check);
      expect(
        _act(idleMin: 10, position: 35400, windingDown: true),
        UnattendedAction.none,
      );
      expect(_act(idleMin: 9, position: 35000), UnattendedAction.none);
      // Before 96% the Away after time still applies.
      expect(_act(idleMin: 10, position: 34000), UnattendedAction.none);
      // A sleep timer's own fade owns the volume; only the pause applies.
      expect(
        _act(idleMin: 10, position: 34600, sleepTimerOn: true),
        UnattendedAction.none,
      );
      expect(
        _act(idleMin: 10, position: 35270, sleepTimerOn: true),
        UnattendedAction.stopBeforeEnd,
      );
      expect(
        _act(idleMin: 10, position: 35000, windingDown: true),
        UnattendedAction.none,
      );
      // It belongs to the end guard, not to the Still listening? switch.
      expect(
        _act(idleMin: 10, position: 34600, checkOn: false),
        UnattendedAction.check,
      );
      expect(
        _act(idleMin: 10, position: 34600, endGuardOn: false),
        UnattendedAction.none,
      );
      expect(
        _act(idleMin: 10, position: 34600, isBook: false),
        UnattendedAction.none,
      );
    });

    test('a short book asks early enough for the whole wind-down', () {
      // A 60 min book pauses at 3513 s at 1x, so the check starts by 3438 s,
      // and at 2x (pause at 3498 s) by 3348 s, not at 96% (3456 s).
      expect(
        _act(idleMin: 10, duration: 3600, position: 3440),
        UnattendedAction.check,
      );
      expect(
        _act(idleMin: 10, duration: 3600, position: 3430),
        UnattendedAction.none,
      );
      expect(
        _act(idleMin: 10, duration: 3600, position: 3350, speed: 2),
        UnattendedAction.check,
      );
    });

    test(
      'lets someone who is there finish, and leaves podcasts and an off switch alone',
      () {
        expect(_act(idleMin: 9, position: 35270), UnattendedAction.none);
        expect(_act(isBook: false, position: 35900), UnattendedAction.check);
        expect(
          _act(endGuardOn: false, checkOn: false, position: 35900),
          UnattendedAction.none,
        );
        expect(
          _act(duration: 0, position: 10, checkOn: false),
          UnattendedAction.none,
        );
      },
    );
  });

  test('unattendedInHours', () {
    bool at(int h, int m, int start, int end) => unattendedInHours(
      now: DateTime(2026, 11, 26, h, m),
      startMinute: start,
      endMinute: end,
    );
    // 22:00 to 06:00 runs past midnight.
    expect(at(22, 0, 1320, 360), isTrue);
    expect(at(3, 0, 1320, 360), isTrue);
    expect(at(6, 0, 1320, 360), isFalse);
    expect(at(9, 34, 1320, 360), isFalse);
    expect(at(21, 59, 1320, 360), isFalse);
    // Same-day hours, and equal ends meaning all day.
    expect(at(14, 0, 780, 960), isTrue);
    expect(at(16, 0, 780, 960), isFalse);
    expect(at(12, 0, 600, 600), isTrue);
  });
}
