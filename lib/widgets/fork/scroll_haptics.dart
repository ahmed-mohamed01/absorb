import 'package:flutter/material.dart';

import '../../services/fork/haptics.dart';

export '../../services/fork/haptics.dart' show ForkHaptics;

/// Scroll haptics. App-wide, from one listener above the navigator: a
/// choice tick (`ForkHaptics.segmentTick`; Android has no constant for a
/// list's end, and its guidance keeps frequent events light) when a fling
/// runs into either end of a list. [forkScrollTick], where a list asks for
/// it (Home's currently reading shelf, the Dashboard widgets): a tick per
/// item it moves past (SEGMENT_TICK, Android's "items in a list"). The
/// Library grid's denser ticks use the very soft SEGMENT_FREQUENT_TICK.
/// Only scrolls a finger started count: a list the app moves itself (back
/// to the top after a filter change, say) stays quiet. Page views don't
/// tick.
bool forkScrollTick(
  ScrollNotification n, {
  double spacing = ForkScrollHaptics.tickSpacing,
}) {
  if (ForkHaptics.homeTicks) {
    _ticks.onScroll(n, spacing, ForkHapticKind.segmentTick);
  }
  return false;
}

/// The Library's scroll ticks, when picked in its sort sheet
/// ([ForkLibraryScrollTicksRow]): one every 200 pixels.
void forkLibraryScrollTick(ScrollNotification n) {
  if (ForkHaptics.libraryTicks) {
    _ticks.onScroll(n, 200, ForkHapticKind.frequentTick);
  }
}

/// Whether each scrollable's current scroll began under a finger. Set by
/// every listener on its start notification (they all see it).
final _byFinger = Expando<bool>();

bool _fingerScroll(ScrollNotification n, Object key) {
  if (n is ScrollStartNotification) _byFinger[key] = n.dragDetails != null;
  return _byFinger[key] ?? false;
}

final _ticks = _ScrollTicks();

class _ScrollTicks {
  /// Travel since the last tick, per scrollable.
  final _travel = Expando<double>();

  DateTime _lastTick = DateTime.fromMillisecondsSinceEpoch(0);

  void onScroll(ScrollNotification n, double spacing, ForkHapticKind kind) {
    final key = n.context;
    if (key == null) return;
    if (!_fingerScroll(n, key) || n is! ScrollUpdateNotification) return;
    final delta = n.scrollDelta;
    if (delta == null || delta == 0 || _isPaged(n)) return;
    final m = n.metrics;
    // Only movement inside the list counts, not a bounce past its ends.
    if (m.pixels <= m.minScrollExtent || m.pixels >= m.maxScrollExtent) return;
    final travel = (_travel[key] ?? 0) + delta.abs();
    if (travel < spacing) {
      _travel[key] = travel;
      return;
    }
    _travel[key] = travel % spacing;
    final now = DateTime.now();
    if (now.difference(_lastTick) < ForkScrollHaptics.minTickGap) return;
    _lastTick = now;
    ForkHaptics.play(kind);
  }

  bool _isPaged(ScrollNotification n) {
    var physics = Scrollable.maybeOf(n.context!)?.widget.physics;
    while (physics != null) {
      if (physics is PageScrollPhysics) return true;
      physics = physics.parent;
    }
    return false;
  }
}

Widget forkScrollHapticsBuilder(BuildContext context, Widget? child) =>
    ForkScrollHaptics(child: child ?? const SizedBox.shrink());

class ForkScrollHaptics extends StatefulWidget {
  const ForkScrollHaptics({super.key, required this.child});

  final Widget child;

  /// Distance between ticks, in logical pixels.
  static const double tickSpacing = 140;

  /// Ticks closer together than this are dropped, so a hard fling buzzes
  /// at most this often instead of continuously.
  static const Duration minTickGap = Duration(milliseconds: 55);

  /// A fling hitting the end bumps only when it still moves this fast
  /// (pixels a second); a list easing to a stop at its end stays quiet.
  static const double bumpSpeed = 400;

  @override
  State<ForkScrollHaptics> createState() => _ForkScrollHapticsState();
}

class _ForkScrollHapticsState extends State<ForkScrollHaptics> {
  /// Scrollables whose current fling has already bumped an end.
  final _bumped = Expando<bool>();

  bool _onScroll(ScrollNotification n) {
    final key = n.context;
    if (key == null || !_fingerScroll(n, key)) return false;
    if (n is ScrollStartNotification) {
      _bumped[key] = null;
    } else if (n is ScrollUpdateNotification) {
      _maybeBump(n, key, n.dragDetails == null);
    } else if (n is OverscrollNotification) {
      _maybeBump(n, key, n.dragDetails == null, velocity: n.velocity);
    }
    return false;
  }

  /// A fling (no finger down) reaching an end. Clamping lists report it as
  /// an overscroll with the leftover speed; bouncing ones as an update past
  /// the end.
  void _maybeBump(
    ScrollNotification n,
    Object key,
    bool ballistic, {
    double? velocity,
  }) {
    if (!ballistic || _bumped[key] == true || !ForkHaptics.edgeBump) return;
    final m = n.metrics;
    if (m.maxScrollExtent <= m.minScrollExtent) return;
    final atEnd =
        m.pixels <= m.minScrollExtent || m.pixels >= m.maxScrollExtent;
    if (!atEnd) return;
    // Bouncing lists give no speed; one frame's travel, at 60 fps, will do.
    final delta = n is ScrollUpdateNotification ? n.scrollDelta ?? 0 : 0.0;
    final speed = velocity?.abs() ?? delta.abs() * 60;
    if (speed < ForkScrollHaptics.bumpSpeed) return;
    _bumped[key] = true;
    ForkHaptics.segmentTick();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: widget.child,
      );
}

/// The Library sort sheet's switch for [forkLibraryScrollTick], styled as
/// the Collapse series row above it.
class ForkLibraryScrollTicksRow extends StatefulWidget {
  const ForkLibraryScrollTicksRow({super.key});

  @override
  State<ForkLibraryScrollTicksRow> createState() =>
      _ForkLibraryScrollTicksRowState();
}

class _ForkLibraryScrollTicksRowState extends State<ForkLibraryScrollTicksRow> {
  void _set(bool v) {
    ForkHaptics.toggle(v);
    setState(() => ForkHaptics.libraryTicks = v);
    ForkHaptics.setLibraryTicks(v);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final on = ForkHaptics.libraryTicks;
    return GestureDetector(
      onTap: () => _set(!on),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        margin: const EdgeInsets.only(bottom: 4),
        decoration: BoxDecoration(
          color: on ? cs.secondary.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(
              Icons.vibration_rounded,
              size: 20,
              color: on ? cs.secondary : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Vibrate while scrolling',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  color: on ? cs.secondary : cs.onSurface,
                ),
              ),
            ),
            Switch(value: on, onChanged: _set, activeThumbColor: cs.secondary),
          ],
        ),
      ),
    );
  }
}
