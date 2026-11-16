/// How long a finger rests on the page before it is selecting a word rather
/// than tapping. The same time the reader gives a swipe to get going.
const kForkLongPress = Duration(milliseconds: 400);

/// True when a finger put down at [downAt] and lifted at [now] was a long
/// press. Without a down time (iOS can miss it) it counts as a tap.
bool forkIsLongPress(DateTime? downAt, DateTime now) =>
    downAt != null && now.difference(downAt) > kForkLongPress;
