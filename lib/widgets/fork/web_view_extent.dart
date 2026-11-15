/// How wide (or tall) to make the reader's web view, in logical pixels, when
/// [logical] is free and the screen has [pixelRatio] screen pixels to one.
///
/// Two things have to hold:
///
/// * The view is a whole number of screen pixels plus a hair. At a ratio
///   like 2.625 a whole pixel count divided back out lands a hair under it
///   (995.9999), which Android truncates for the web view but rounds for its
///   holder, leaving a dark hairline down the page's edge.
/// * That pixel count is (close to) a whole number of CSS pixels. Chrome lays
///   the page out at a whole CSS width, rounded up, and squeezes it into the
///   view: 934 screen pixels at 2.28125 are 409.42 CSS pixels, laid out at
///   410, so the live text is drawn 0.14% narrower and soft. The text edge
///   then jumped a pixel each time the page curl's picture of the page gave
///   way to the live page.
///
/// So the widest whole CSS size that fits, up to [maxGiveUp] pixels narrower,
/// whose screen size is within [tolerance] of a whole screen pixel, is used.
double forkWebViewExtent(double logical, double pixelRatio, {int maxGiveUp = 8, double tolerance = 0.1}) {
  if (!logical.isFinite || pixelRatio <= 0) return logical;
  // Kept a hair inside the space, so the hair added below still fits.
  final widest = (logical - 0.02 / pixelRatio).floorToDouble();
  if (widest <= 0) return logical;
  var css = widest;
  for (var n = widest; n >= 1 && n >= widest - maxGiveUp; n--) {
    final screen = n * pixelRatio;
    if (screen - (screen + 1e-6).floorToDouble() <= tolerance) {
      css = n;
      break;
    }
  }
  final px = (css * pixelRatio + 1e-6).floorToDouble();
  return px <= 0 ? logical : (px + 0.01) / pixelRatio;
}
