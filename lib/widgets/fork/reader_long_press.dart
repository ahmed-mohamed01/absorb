/// How long a finger rests on the page before it is selecting a word rather
/// than tapping. The same time the reader gives a swipe to get going.
const kForkLongPress = Duration(milliseconds: 400);

/// True when a finger put down at [downAt] and lifted at [now] was a long
/// press. Without a down time (iOS can miss it) it counts as a tap.
bool forkIsLongPress(DateTime? downAt, DateTime now) =>
    downAt != null && now.difference(downAt) > kForkLongPress;

/// Whether a held press that has lifted still counts as a tap: only when no
/// word got selected, here ([flutterSelection]) or on the page
/// ([pageSelection], the page's answer). An answer other than `false`, such
/// as none from a page that could not be asked, keeps the page where it is.
bool forkHeldPressTaps({
  required bool flutterSelection,
  required Object? pageSelection,
}) => !flutterSelection && pageSelection == false;
