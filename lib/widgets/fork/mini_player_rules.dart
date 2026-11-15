// Fork-owned: the mini player's decisions, kept free of Flutter so they can
// be unit-tested (test/fork/mini_player_hide_test.dart). `mini_player.dart`
// applies them.

/// Whether opening an ebook hides the mini player: only with nothing
/// playing, so a read-along or a book on in the background keeps it.
bool forkMiniPlayerHidesForReading({required bool playing}) => !playing;

/// Whether a hidden mini player comes back: when audio starts playing, a
/// book loaded or resumed, not on every update while it plays.
bool forkMiniPlayerReturns({required bool wasPlaying, required bool playing}) =>
    playing && !wasPlaying;

/// Whether a cast counts as playing: buffering after a seek or a stall is
/// still playing, as the cast service itself treats it. Counted as stopped,
/// a buffering cast escaped a clear's pause and brought a hidden card back.
bool forkCastAudible({required bool playing, required bool buffering}) =>
    playing || buffering;

/// Whether a sideways swipe that moved [x] pixels and let go at [vx] pixels
/// a second clears the card [width] wide: thrown fast in the direction it
/// moved, or past a third of the way.
bool forkSwipeClears({
  required double x,
  required double vx,
  required double width,
}) => (vx.abs() > 800 && vx.sign == x.sign) || x.abs() > width * 0.35;

/// Whether a swipe down that folded the card [hide] of the way (0 to 1) and
/// let go at [v] card heights a second hides it.
bool forkSwipeHides({required double hide, required double v}) =>
    v > 2 || (v > -2 && hide > 0.4);
