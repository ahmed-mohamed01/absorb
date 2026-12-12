const bool kForkIconBar = true;
const bool kForkWavyBar = true;

/// The full player keeps the card's button sizes; upstream draws them up to a
/// quarter bigger there.
const bool kForkPlayerButtonsStayCardSize = true;

/// The upright full player's progress bars and times start in line with the
/// top buttons, whatever the cover's shape; upstream lines them up with its
/// wider cover, and leaves them in for a rectangular one. Landscape and the
/// desktop player keep upstream's spacing.
const bool kForkPlayerBarsFollowButtons = true;
const double kForkPlayerBarInset = 20;

/// How much of the width the cover takes: upstream's 85% on the card, easing
/// to 82% in the full player ([grow] 1), where upstream widens it to 95%.
double forkPlayerCoverShare(double grow) => 0.85 - 0.03 * grow;

/// Extra room on each side of the full player's playback buttons, so the
/// outer circles line up with the top buttons 20dp from the edge: upstream
/// pads the row by 10, and a circle is drawn about 4 inside its box. Less
/// when a [width] too narrow for the row would squeeze the tap areas.
double forkPlayerControlsInset({
  required double grow,
  required double width,
  required bool longSkip,
  required bool playButton,
}) {
  // The boxes as CardPlaybackControls sizes them, side by side.
  final double buttons;
  if (longSkip && playButton) {
    buttons = 2 * 46 + 2 * 54 + 2 * 48 + 56;
  } else {
    buttons = 2 * 52 + 2 * 60 + (longSkip ? 2 * 48 : 0) + (playButton ? 65 : 0);
  }
  return (6 * grow).clamp(0.0, ((width - buttons) / 2).clamp(0.0, 6.0));
}

/// The book progress strip's thickness: upstream's 3.5 on the card (null),
/// easing to 5 in the full player. A compact layout (a short screen,
/// landscape on a phone, or large text) keeps upstream's, since the times sit
/// right under the strip there.
double? forkPlayerBookBarHeight(double grow, bool compact) =>
    compact || grow <= 0 ? null : 3.5 + 1.5 * grow;
