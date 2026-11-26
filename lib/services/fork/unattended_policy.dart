// Fork-owned: when listening counts as unattended, and what to do about it.
// Pure, so it can be tested; unattended_listening.dart acts on it. See
// FORK_NOTES.md.
import 'dart:math';

/// Where BookOrbit marks a book finished: once its audio passes 98%.
const forkUnattendedFinishFraction = 0.98;

/// Listening time kept before [forkUnattendedFinishFraction] when nobody is
/// there: the pause lands this far short of it, so a 5 s check never misses.
const forkUnattendedFinishMargin = Duration(seconds: 15);

/// From here, a book nobody has touched for [forkUnattendedEndIdle] asks
/// "Still listening?", whatever the Away after time, so someone asleep near
/// the end is caught before the book finishes.
const forkUnattendedEndCheckFraction = 0.96;

/// Listening time the near-end check keeps before the pause: the one-minute
/// wind-down plus a check's slack, so a short book still gets its whole
/// minute to answer.
const forkUnattendedEndCheckLead = Duration(seconds: 75);

/// How long without a touch counts as away near the end of a book.
const forkUnattendedEndIdle = Duration(minutes: 10);

/// How long the "Still listening?" wind-down lasts before playback stops.
const forkStillListeningWindDown = Duration(seconds: 60);

/// How long without a touch counts as away, unless changed in Fork settings.
const forkUnattendedDefaultMinutes = 45;

/// The night hours used when "Only at night" is on, as minutes after
/// midnight, unless changed in Fork settings.
const forkUnattendedNightStartDefault = 22 * 60;
const forkUnattendedNightEndDefault = 6 * 60;

/// The choices offered for how long without a touch counts as away.
const forkUnattendedMinuteChoices = [30, 45, 60, 90];

enum UnattendedAction {
  /// Someone is there, or nothing is playing.
  none,

  /// Ask "Still listening?": chime, fade, and stop unless answered.
  check,

  /// Stop now: the book is about to run into its end with nobody there.
  stopBeforeEnd,
}

/// What to do on a check of the player. [idle] is the time since the last
/// interaction; [position] and [duration] are in seconds.
UnattendedAction unattendedAction({
  required bool playing,
  required bool isBook,
  required Duration idle,
  required Duration limit,
  required bool checkOn,
  required bool endGuardOn,
  required bool sleepTimerOn,
  required bool windingDown,
  required double position,
  bool inHours = true,
  required double duration,
  double speed = 1.0,
}) {
  if (!playing) return UnattendedAction.none;
  // Outside the hours nothing new starts; a wind-down already going finishes.
  if (!inHours && !windingDown) return UnattendedAction.none;
  if (endGuardOn && isBook && duration > 0) {
    final endIdle = limit < forkUnattendedEndIdle
        ? limit
        : forkUnattendedEndIdle;
    if (idle >= endIdle) {
      final pace = speed > 0 ? speed : 1.0;
      final pauseAt = unattendedPauseAt(duration: duration, speed: pace);
      // Only a wind-down that would run into the finish pauses at once.
      // Past the finish there is nothing left to guard, so it fades as usual.
      if (position >= pauseAt &&
          position < duration * forkUnattendedFinishFraction) {
        return UnattendedAction.stopBeforeEnd;
      }
      final checkFrom = min(
        duration * forkUnattendedEndCheckFraction,
        pauseAt - forkUnattendedEndCheckLead.inSeconds * pace,
      );
      // Past checkFrom it fades first, however late the idle time ran out.
      // With a sleep timer set the timer's own fade owns the volume, so only
      // the pause applies.
      if (position >= checkFrom) {
        return windingDown || sleepTimerOn
            ? UnattendedAction.none
            : UnattendedAction.check;
      }
    }
  }
  if (idle < limit) return UnattendedAction.none;
  // A sleep timer someone set is already their answer to falling asleep.
  if (checkOn && !sleepTimerOn && !windingDown) return UnattendedAction.check;
  return UnattendedAction.none;
}

/// The last spot an unattended book may play to, in seconds: just short of
/// BookOrbit's finish.
double unattendedPauseAt({required double duration, double speed = 1.0}) =>
    duration * forkUnattendedFinishFraction -
    forkUnattendedFinishMargin.inSeconds * (speed > 0 ? speed : 1.0);

/// Whether [now] falls in the hours from [startMinute] to [endMinute]
/// (minutes after midnight), which may run past midnight. Equal ends mean
/// all day.
bool unattendedInHours({
  required DateTime now,
  required int startMinute,
  required int endMinute,
}) {
  final m = now.hour * 60 + now.minute;
  if (startMinute == endMinute) return true;
  if (startMinute < endMinute) return m >= startMinute && m < endMinute;
  return m >= startMinute || m < endMinute;
}
