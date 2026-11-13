// Fork-owned: when listening counts as unattended, and what to do about it.
// Pure, so it can be tested; unattended_listening.dart acts on it. See
// FORK_NOTES.md.
import 'dart:math';

/// How far through a book playback may run while nobody is there. BookOrbit
/// finishes a book once its audio passes 98%, so an unattended player stops
/// short of that and never sends a finish nobody heard.
const forkUnattendedEndFraction = 0.97;

/// From here to [forkUnattendedEndFraction], a book nobody has touched for
/// [forkUnattendedEndIdle] asks "Still listening?", whatever the Away after
/// time, so someone asleep near the end is caught before the book finishes.
const forkUnattendedEndCheckFraction = 0.96;

/// Listening time the near-end check keeps before the stop at
/// [forkUnattendedEndFraction]: the one-minute wind-down plus a check's slack,
/// so a short book still gets its whole minute to answer.
const forkUnattendedEndCheckLead = Duration(seconds: 75);

/// How long without a touch counts as away near the end of a book.
const forkUnattendedEndIdle = Duration(minutes: 10);

/// How long the "Still listening?" wind-down lasts before playback stops.
const forkStillListeningWindDown = Duration(seconds: 60);

/// How long without a touch counts as away, unless changed in Fork settings.
const forkUnattendedDefaultMinutes = 45;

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
  required double duration,
  double speed = 1.0,
}) {
  if (!playing) return UnattendedAction.none;
  if (endGuardOn && isBook && duration > 0) {
    final endIdle = limit < forkUnattendedEndIdle
        ? limit
        : forkUnattendedEndIdle;
    if (idle >= endIdle) {
      if (position >= duration * forkUnattendedEndFraction) {
        return UnattendedAction.stopBeforeEnd;
      }
      // The check starts early enough for its wind-down to end before the
      // stop. With a sleep timer set the timer's own fade owns the volume, so
      // only the stop applies.
      final lead =
          forkUnattendedEndCheckLead.inSeconds * (speed > 0 ? speed : 1.0);
      final checkFrom = min(
        duration * forkUnattendedEndCheckFraction,
        duration * forkUnattendedEndFraction - lead,
      );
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

/// Where an unattended stop goes back to: the spot of the last interaction,
/// when it was on this same item and behind where playback is now.
double? unattendedRewindTo({
  required String? itemId,
  required double position,
  required String? touchedItemId,
  required double? touchedPosition,
}) {
  if (itemId == null || itemId != touchedItemId || touchedPosition == null) {
    return null;
  }
  return touchedPosition < position ? touchedPosition : null;
}

/// "12 min" or "1 h 5 min", for how far a stop went back.
String unattendedSpan(double seconds) {
  final m = (seconds / 60).round();
  if (m < 1) return 'under a minute';
  if (m < 60) return '$m min';
  final h = m ~/ 60;
  final r = m % 60;
  return r == 0 ? '$h h' : '$h h $r min';
}
