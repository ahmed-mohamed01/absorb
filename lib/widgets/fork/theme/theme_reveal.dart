// Fork-owned: the circular reveal when the theme or its mode changes. The
// screen as it was is held over the app and a growing circle from the last tap
// cuts it away, showing the new theme beneath. main.dart wraps the app in it
// (its builder hook); ForkTheme.beforeChange asks it for the snapshot. See
// FORK_NOTES.md.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../main.dart' show einkModeNotifier;
import '../../../services/fork/theme/theme_store.dart';
import 'backdrop.dart';

/// main.dart's `MaterialApp.builder` hook.
Widget forkThemeRevealBuilder(BuildContext context, Widget? child) =>
    ForkThemeReveal(child: child ?? const SizedBox.shrink());

class ForkThemeReveal extends StatefulWidget {
  final Widget child;
  const ForkThemeReveal({super.key, required this.child});

  /// The old screen while it is being revealed away.
  static const overlayKey = ValueKey('forkThemeRevealOverlay');

  @override
  State<ForkThemeReveal> createState() => _ForkThemeRevealState();
}

class _ForkThemeRevealState extends State<ForkThemeReveal> with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 520);

  final _boundary = GlobalKey();
  late final AnimationController _reveal = AnimationController(vsync: this, duration: _duration);
  late final Animation<double> _eased = CurvedAnimation(parent: _reveal, curve: Curves.easeInOutCubic);

  ui.Image? _old;
  Offset _origin = Offset.zero;
  Offset? _lastTap;
  DateTime? _lastTapAt;

  @override
  void initState() {
    super.initState();
    ForkTheme.beforeChange = _capture;
    _reveal.addStatusListener((s) {
      if (s == AnimationStatus.completed) _clear();
    });
  }

  @override
  void dispose() {
    if (ForkTheme.beforeChange == _capture) ForkTheme.beforeChange = null;
    _reveal.dispose();
    _old?.dispose();
    super.dispose();
  }

  void _clear() {
    if (_old == null) return;
    final old = _old;
    setState(() => _old = null);
    // Dispose once the frame without the overlay is drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  /// Takes the screen as it is now, before the change reaches a frame.
  void _capture() {
    if (!mounted || einkModeNotifier.value || MediaQuery.disableAnimationsOf(context)) return;
    // Mid-reveal the boundary holds the half-shown new theme, not the old one;
    // the running reveal carries on to whatever is worn now.
    if (_reveal.isAnimating) return;
    final now = DateTime.now();
    final box = _boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize) return;
    if (kDebugMode && box.debugNeedsPaint) return;
    final ui.Image image;
    try {
      image = box.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
    } catch (_) {
      return;
    }
    final tap = _lastTap, tapAt = _lastTapAt;
    final fromTap = tap != null && tapAt != null && now.difference(tapAt) < const Duration(seconds: 2);
    final previous = _old;
    setState(() {
      _old = image;
      _origin = fromTap ? tap : box.size.center(Offset.zero);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => previous?.dispose());
    _reveal.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final old = _old;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        _lastTap = e.position;
        _lastTapAt = DateTime.now();
      },
      child: Stack(
        alignment: Alignment.topLeft,
        children: [
          RepaintBoundary(
            key: _boundary,
            child: ForkThemeScope(child: widget.child),
          ),
          if (old != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(key: ForkThemeReveal.overlayKey, painter: _RevealPainter(old, _origin, _eased)),
              ),
            ),
        ],
      ),
    );
  }
}

/// The old screen with a hole of growing radius at [origin].
class _RevealPainter extends CustomPainter {
  final ui.Image image;
  final Offset origin;
  final Animation<double> progress;
  _RevealPainter(this.image, this.origin, this.progress) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    // Far enough to clear the corner furthest from the tap.
    final reach = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((c) => (c - origin).distance).reduce(math.max);
    final hole = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: origin, radius: reach * progress.value));
    canvas.save();
    canvas.clipPath(hole);
    paintImage(
      canvas: canvas,
      rect: Offset.zero & size,
      image: image,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.low,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RevealPainter old) => old.image != image || old.origin != origin;
}
