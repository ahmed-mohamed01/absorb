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
}) => unattendedAction(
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

    test(
      'leaves a sleep timer someone set to do its job, and does not ask twice',
      () {
        expect(_act(sleepTimerOn: true), UnattendedAction.none);
        expect(_act(windingDown: true), UnattendedAction.none);
        expect(_act(checkOn: false), UnattendedAction.none);
      },
    );

    test(
      'stops before the end of a book nobody is hearing, before BookOrbit would finish it',
      () {
        expect(_act(position: 36000 * 0.97), UnattendedAction.stopBeforeEnd);
        // Even with a sleep timer running or mid wind-down: the end comes first.
        expect(
          _act(position: 35500, sleepTimerOn: true),
          UnattendedAction.stopBeforeEnd,
        );
        expect(
          _act(position: 35500, windingDown: true),
          UnattendedAction.stopBeforeEnd,
        );
        expect(forkUnattendedEndFraction, lessThan(0.98));
      },
    );

    test('near the end, asks after ten minutes, and stops at 97%', () {
      // 96% of 36000 s is 34560 s; 97% is 34920 s.
      expect(_act(idleMin: 10, position: 34600), UnattendedAction.check);
      expect(
        _act(idleMin: 10, position: 34950),
        UnattendedAction.stopBeforeEnd,
      );
      expect(_act(idleMin: 9, position: 34950), UnattendedAction.none);
      // Before 96% the Away after time still applies.
      expect(_act(idleMin: 10, position: 34000), UnattendedAction.none);
      // A sleep timer's own fade owns the volume; only the stop applies.
      expect(
        _act(idleMin: 10, position: 34600, sleepTimerOn: true),
        UnattendedAction.none,
      );
      expect(
        _act(idleMin: 10, position: 34950, sleepTimerOn: true),
        UnattendedAction.stopBeforeEnd,
      );
      expect(
        _act(idleMin: 10, position: 34600, windingDown: true),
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
      // A 60 min book: 97% is 3492 s, so at 1x the check starts by 3417 s,
      // and at 2x by 3342 s, not at 96% (3456 s).
      expect(
        _act(idleMin: 10, duration: 3600, position: 3420),
        UnattendedAction.check,
      );
      expect(
        _act(idleMin: 10, duration: 3600, position: 3410),
        UnattendedAction.none,
      );
      expect(
        _act(idleMin: 10, duration: 3600, position: 3345, speed: 2),
        UnattendedAction.check,
      );
    });

    test(
      'lets someone who is there finish, and leaves podcasts and an off switch alone',
      () {
        expect(_act(idleMin: 9, position: 35900), UnattendedAction.none);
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

  group('unattendedRewindTo', () {
    test('goes back to the last touch on the same item', () {
      expect(
        unattendedRewindTo(
          itemId: 'a',
          position: 900,
          touchedItemId: 'a',
          touchedPosition: 300,
        ),
        300,
      );
    });

    test('stays put for another item, no touch, or a touch ahead', () {
      expect(
        unattendedRewindTo(
          itemId: 'a',
          position: 900,
          touchedItemId: 'b',
          touchedPosition: 300,
        ),
        isNull,
      );
      expect(
        unattendedRewindTo(
          itemId: 'a',
          position: 900,
          touchedItemId: 'a',
          touchedPosition: null,
        ),
        isNull,
      );
      expect(
        unattendedRewindTo(
          itemId: 'a',
          position: 900,
          touchedItemId: 'a',
          touchedPosition: 950,
        ),
        isNull,
      );
      expect(
        unattendedRewindTo(
          itemId: null,
          position: 900,
          touchedItemId: null,
          touchedPosition: 300,
        ),
        isNull,
      );
    });
  });

  test('unattendedSpan', () {
    expect(unattendedSpan(20), 'under a minute');
    expect(unattendedSpan(12 * 60), '12 min');
    expect(unattendedSpan(65 * 60), '1 h 5 min');
    expect(unattendedSpan(120 * 60), '2 h');
  });
}
