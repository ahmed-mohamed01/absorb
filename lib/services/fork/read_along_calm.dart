/// Decides when the read along mark should jump rather than slide.
///
/// A sliding mark makes the reader's web view redraw every frame, and the
/// menu or a sheet animating over it stutters. So the mark holds still while
/// something covers the page, and for [settle] after it goes, while it is
/// still animating away.
///
/// The cover going is noticed from any check, so every way the menu closes
/// (a tap, its auto-hide timer, Back) gets the same settle time.
class ReadAlongCalm {
  ReadAlongCalm({this.settle = const Duration(milliseconds: 450)});

  final Duration settle;

  bool _covered = false;
  Duration? _till;

  /// [now] is a monotonic time, so a clock change cannot cut the settle short
  /// or hold it forever.
  bool wanted({required bool covered, required Duration now}) {
    if (_covered && !covered) _till = now + settle;
    _covered = covered;
    if (covered) return true;
    final till = _till;
    return till != null && now < till;
  }
}
