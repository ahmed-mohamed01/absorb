// Fork-owned: frees the reader's page pictures once nothing holds them.

/// The page pictures a reader has made, freed as soon as nothing holds them.
///
/// A full-screen picture of the page is tens of megabytes of graphics memory
/// that Dart's collector cannot see, so a picture the reader let go of (a
/// page pictured again, an old turn-back picture pushed out) waited for a
/// collection that rarely came. After a few turns the app ran short of
/// memory and every turn slowed. The reader keeps its pictures in upstream's
/// fields and drops them in many places; rather than hook each one, every
/// new picture frees the ones none of those fields hold.
///
/// A picture is never freed in its first [grace]: a turn holds the one it
/// just made in a local for up to 700 ms before it lands in a field. Kept
/// short, since quick turns make two or three full-screen pictures a second.
class ForkPagePictures<T extends Object> {
  ForkPagePictures(
    this._free, {
    this.grace = const Duration(seconds: 2),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final void Function(T picture) _free;
  final Duration grace;
  final DateTime Function() _clock;
  final List<(T, DateTime)> _made = [];

  int get length => _made.length;

  /// Frees the pictures [holds] no longer claims, then keeps [picture].
  void add(T picture, bool Function(T picture) holds) {
    sweep(holds);
    _made.add((picture, _clock()));
  }

  /// Frees every picture past its [grace] that [holds] does not claim.
  void sweep(bool Function(T picture) holds) {
    final now = _clock();
    _made.removeWhere((entry) {
      final (picture, at) = entry;
      if (now.difference(at) < grace || holds(picture)) return false;
      _free(picture);
      return true;
    });
  }

  /// The reader is closing: frees them all.
  void freeAll() {
    for (final (picture, _) in _made) {
      _free(picture);
    }
    _made.clear();
  }
}

/// Whether a turn's picture of the page it landed on, taken leaving the
/// page at [from], still shows the page now at [now]: the turn did land
/// elsewhere ([from] is not [now], so it was not laid back down) and the
/// page's look has not changed since ([looksThen] and [looksNow] count
/// those changes), and the page has moved at most once since, for that
/// turn ([movesSince]): a jump or another turn after it lands elsewhere.
bool forkLandingPictureFits({
  required String from,
  required String? now,
  required int looksThen,
  required int looksNow,
  required int movesSince,
}) => now != null && now != from && looksThen == looksNow && movesSince <= 1;

/// Whether a finger landing now is held for a drag after the turn still
/// settling, rather than dropped (upstream drops it, and a quick swipe then
/// changed the page without a turn drawn).
bool forkSwipeWaitsForTurn({
  required bool curlOn,
  required bool curling,
  required bool selecting,
}) => curlOn && curling && !selecting;

/// How long a swipe waits for the turn before it to end before giving up.
const forkSwipeTurnWait = Duration(seconds: 1);
