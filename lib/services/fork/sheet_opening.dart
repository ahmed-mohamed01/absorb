// Fork-owned: how stackable sheets open (Settings > Appearance > Sheet
// opening). Pure logic so it can be unit-tested; the stored choice lives in
// ForkSettings and the hook in widgets/stackable_sheet.dart. See FORK_NOTES.md.

/// Slide is the fork's spring from the bottom; grow is upstream's
/// `GrowFromOrigin`, the sheet growing out of the cover that was tapped.
enum ForkSheetOpening { slide, grow }

const String forkSheetOpenKey = 'fork_sheet_open';

const Map<ForkSheetOpening, String> forkSheetOpeningLabels = {
  ForkSheetOpening.slide: 'Slide',
  ForkSheetOpening.grow: 'Grow from cover',
};

/// Reads a stored value; anything unknown or missing slides.
ForkSheetOpening parseForkSheetOpening(String? stored) =>
    stored == ForkSheetOpening.grow.name
    ? ForkSheetOpening.grow
    : ForkSheetOpening.slide;

/// Whether a sheet should look for a cover to grow out of. E-ink always
/// slides: the grow animates every frame, which its screen smears.
bool forkSheetGrows(ForkSheetOpening choice, {required bool eink}) =>
    !eink && choice == ForkSheetOpening.grow;

/// Whether the fork's spring drives the sheet route. A growing sheet keeps
/// upstream's own timing, and e-ink keeps the default, which its screen
/// redraws once. A caller's own style always wins.
bool forkSheetSprings({required bool eink, required bool growing}) =>
    !eink && !growing;
