// Fork-owned: folds a long list of an entry's other names, as BookOrbit's
// story guide viewer does (`folded-list.ts`). See FORK_NOTES.md.
library;

/// How many of an entry's other names show before the rest fold away.
const kNamesShown = 4;

/// The first [shown] items, or all of them when folding would hide only one.
List<T> foldedList<T>(List<T> items, int shown) =>
    items.length > shown + 1 ? items.sublist(0, shown) : items;

/// "+3 more": the names a fold hides.
String moreNamesLabel(int hidden) => '+$hidden more';
