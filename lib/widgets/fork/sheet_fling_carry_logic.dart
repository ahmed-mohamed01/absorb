/// Upward release speed (logical px/s) that counts as a fling worth
/// carrying into the content. Slower releases only open the sheet.
const double kSheetCarryMinVelocity = 800;

/// Whether the sheet is at its max size, by the same test Flutter's
/// `DraggableScrollableSheet` uses before it hands scrolling to the list.
///
/// A looser check would fire the carry a frame early, while the sheet is
/// still snapping, and the sheet would restart its own snap instead.
bool sheetAtMax(double extent, double maxExtent) => extent >= maxExtent;

/// The speed to carry into the list when the last finger lifts, or null.
///
/// [upwardSpeed] is positive when the finger moved up. Only a single-finger
/// gesture that grew a sheet still short of max carries: with a second
/// finger the scroll view follows the other finger, not this speed.
double? sheetCarryVelocity({
  required double upwardSpeed,
  required bool grewSheet,
  required bool atMax,
  required bool multiTouch,
}) {
  if (multiTouch || !grewSheet || atMax) return null;
  return upwardSpeed >= kSheetCarryMinVelocity ? upwardSpeed : null;
}
