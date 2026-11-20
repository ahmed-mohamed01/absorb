// Fork copy of upstream `lib/widgets/page_curl.dart`, changed for the fork. Upstream changes to
// that file are listed by scripts/fork/drift.py; port them here.
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:fork_assets/fork_assets.dart';

export 'reader_long_press.dart';

/// Page turns drawn over pictures of the page.
const kDrawnTurnStyles = ['curl', 'flip', 'ripple'];

/// Drives a [PageCurlLayer]: the reader hands it pictures of pages and the
/// finger's position, and the layer draws and animates the turn.
class PageCurlController {
  _PageCurlLayerState? _layer;

  bool get showing => _layer?._top != null;
  Size get size => _layer?._size ?? Size.zero;

  /// Lays [top] over the page, with [under] beneath it (the live page shows
  /// through when null). [away] is how far it has turned: 0 whole, 1 gone.
  /// [grabY] is the height a curl is held at; [origin] is where the other
  /// turns start from.
  /// [blankUnder] shows plain paper past a curl instead of the live page,
  /// until [revealUnder]: the live page may not have turned yet.
  void show(ui.Image top,
          {ui.Image? under, double away = 0, double? grabY, Offset? origin, bool blankUnder = false}) =>
      _layer?._show(top, under, away, grabY, origin, blankUnder);

  /// The live page has turned: let it show past the curl.
  void revealUnder() => _layer?._revealUnder();

  /// Moves the turn to [point]: the edge in hand for a curl, and for the
  /// others how far across the page it has come.
  void follow(Offset point) => _layer?._follow(point);

  /// Turns the page the rest of the way off, or lays it back down.
  /// [laying] plays a curl as a page being laid down rather than one let go
  /// of: gathering speed and landing, instead of starting fast and easing.
  Future<void> settle({required bool away, bool laying = false}) =>
      _layer?._settle(away, laying) ?? Future.value();

  /// Draws the turn slowly on toward [point] while something is awaited, so
  /// the page doesn't stand still; a [settle] carries on from wherever it is.
  void creep(Offset point, Duration duration) => _layer?._creep(point, duration);

  /// Plays the rest of the running turn quickly.
  void hurry() => _layer?._hurry();

  /// A turn back is coming but the page it brings is still being pictured:
  /// shade the edge it comes in over, so the turn answers the tap at once.
  void stirBack() => _layer?._stirBack();

  void hide() => _layer?._hide();

  /// Whether the layer is showing [image], as the page or the one under it.
  bool holds(ui.Image image) =>
      identical(_layer?._top, image) || identical(_layer?._under, image);
}

/// A page turn drawn over the reader. The page itself is a web view that
/// can't be bent or dissolved, so a picture of it turns while the real page
/// has already turned underneath.
class PageCurlLayer extends StatefulWidget {
  const PageCurlLayer({
    super.key,
    required this.controller,
    required this.pageColor,
    this.style = 'curl',
    this.inset = EdgeInsets.zero,
    this.rightToLeft = false,
  });

  final PageCurlController controller;
  final Color pageColor;

  /// One of [kDrawnTurnStyles].
  final String style;

  /// Where the pictured page sits inside this layer; the rest is plain page.
  final EdgeInsets inset;
  final bool rightToLeft;

  @override
  State<PageCurlLayer> createState() => _PageCurlLayerState();
}

class _Shaders {
  static ui.FragmentProgram? ripple;
  static ui.FragmentProgram? curl;
  static Future<void>? _loading;

  static Future<void> load() => _loading ??= () async {
        try {
          ripple = await ui.FragmentProgram.fromAsset('shaders/page_ripple.frag');
        } catch (e) {
          debugPrint('[PageTurn] the ripple shader did not load: $e');
        }
        try {
          curl = await ui.FragmentProgram.fromAsset(forkPageCurlShader);
        } catch (e) {
          debugPrint('[PageTurn] the curl shader did not load: $e');
        }
      }();
}

class _PageCurlLayerState extends State<PageCurlLayer> with TickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this);
  ui.Image? _top;
  ui.Image? _under;
  // How much plain paper covers the live page past a curl: all of it until
  // the live page has turned, then fading quickly away.
  late final AnimationController _blank =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 70));
  // The shade over the left edge while a page turning back is pictured.
  late final AnimationController _stir =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  Size _size = Size.zero;
  double _grabY = 0;
  Offset _origin = Offset.zero;
  Offset _finger = Offset.zero;
  bool _settling = false;
  Offset _from = Offset.zero;
  Offset _to = Offset.zero;
  ui.FragmentShader? _ripple;
  ui.FragmentShader? _roll;
  Completer<void>? _settled;

  @override
  void initState() {
    super.initState();
    widget.controller._layer = this;
    _Shaders.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(PageCurlLayer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      if (old.controller._layer == this) old.controller._layer = null;
      widget.controller._layer = this;
    }
  }

  @override
  void dispose() {
    if (widget.controller._layer == this) widget.controller._layer = null;
    // Whoever waits on a turn playing out goes on.
    _finishSettle();
    _FlipPainter.release();
    _anim.dispose();
    _blank.dispose();
    _stir.dispose();
    _ripple?.dispose();
    _roll?.dispose();
    super.dispose();
  }

  Offset _at(double away) => Offset(_size.width - 2 * _size.width * away, _grabY);

  void _show(ui.Image top, ui.Image? under, double away, double? grabY, Offset? origin, bool blankUnder) {
    _anim.stop();
    _finishSettle();
    setState(() {
      _top = top;
      _under = under;
      _blank.value = blankUnder && under == null ? 1 : 0;
      _settling = false;
      _grabY = (grabY ?? _size.height * 0.88).clamp(0.0, _size.height);
      _origin = origin ?? Offset(_size.width * 0.8, _size.height * 0.5);
      _finger = _at(away);
    });
    if (widget.style == 'flip') _FlipPainter.warm(_Page(widget.pageColor, widget.inset), top, _size);
    // The page turning back has come: its own shadow takes over from the
    // shade, which goes as the page comes in.
    if (under != null && _stir.value > 0) {
      unawaited(_stir.animateTo(0, duration: const Duration(milliseconds: 160), curve: Curves.easeOut));
    }
  }

  void _stirBack() {
    if (_top == null) return;
    unawaited(_stir.animateTo(1, curve: Curves.easeOut));
  }

  void _revealUnder() {
    if (_blank.value == 0) return;
    unawaited(_blank.animateTo(0, curve: Curves.easeOut));
  }

  void _follow(Offset point) {
    if (_top == null) return;
    _anim.stop();
    _finishSettle();
    setState(() {
      _settling = false;
      _finger = point;
    });
  }

  /// Where the turn is drawn right now.
  Offset get _now => _settling ? Offset.lerp(_from, _to, _anim.value)! : _finger;

  void _creep(Offset point, Duration duration) {
    if (_top == null) return;
    _from = _now;
    _anim.stop();
    _finishSettle();
    _to = point;
    _anim.duration = duration;
    _anim.value = 0;
    setState(() => _settling = true);
    unawaited(_anim.animateTo(1, curve: Curves.easeOut));
  }

  Future<void> _settle(bool away, bool laying) {
    if (_top == null || _size.isEmpty) return Future.value();
    _from = _now;
    _anim.stop();
    _finishSettle();
    _to = _at(away ? 1 : 0);
    final span = ((_to.dx - _from.dx).abs() / (2 * _size.width)).clamp(0.0, 1.0);
    final curl = widget.style == 'curl' || widget.style == 'flip';
    // Timed on Play Books: a whole curl takes about 220ms. Let go of, it
    // carries on from the hand at speed and eases into place; laid down, it
    // gathers speed and lands. The others take their time so the effect
    // can be seen.
    final full = curl ? 150 : 1150;
    _anim.duration = Duration(milliseconds: ((curl ? 80 : 150) + full * span).round());
    _anim.value = 0;
    setState(() => _settling = true);
    final done = _settled = Completer<void>();
    // A flip laid down comes in from out of sight, so it starts at speed too:
    // gathering speed, it would spend its first moments unseen.
    final layingCurve = widget.style == 'flip' ? Curves.easeOutCubic : Curves.easeIn;
    unawaited(_anim.animateTo(1, curve: !curl ? Curves.easeInOutSine : (laying ? layingCurve : Curves.easeOutCubic)).then((_) => _landed(done)));
    return done.future;
  }

  void _landed(Completer<void> done) {
    if (done.isCompleted) return;
    if (mounted && identical(done, _settled)) {
      _settling = false;
      _finger = _to;
    }
    done.complete();
  }

  void _hurry() {
    final done = _settled;
    if (done == null || done.isCompleted || !_anim.isAnimating) return;
    final left = 1 - _anim.value;
    unawaited(_anim
        .animateTo(1, duration: Duration(milliseconds: (40 + 180 * left).round()), curve: Curves.easeOut)
        .then((_) => _landed(done)));
  }

  /// Lets whoever waits on a settle go when something else cuts it short.
  void _finishSettle() {
    final done = _settled;
    _settled = null;
    if (done != null && !done.isCompleted) done.complete();
  }

  void _hide() {
    _anim.stop();
    _finishSettle();
    final top = _top;
    if (top == null) return;
    if (_stir.value > 0 && _under == null) {
      // A page turning back that never came (the start of the book, or a
      // turn cut short): its shade goes as it came, over the page that
      // stayed, rather than all at once.
      _stir.animateTo(0, duration: const Duration(milliseconds: 140), curve: Curves.easeOut).then((_) {
        if (mounted && identical(_top, top) && _under == null) _clear();
      });
      return;
    }
    _clear();
  }

  void _clear() {
    setState(() {
      _top = null;
      _under = null;
      _blank.value = 0;
      _stir.value = 0;
      _settling = false;
    });
    // The turn is over: the whole page drawn for it is a page of graphics
    // memory, and the next turn draws its own.
    _FlipPainter.release();
  }

  /// The page is held by a corner: the bottom one unless the finger took it
  /// near the top. However the finger wanders, the corner only rises toward
  /// the middle of the page, and only while the page is part way over, so the
  /// fold leans the way paper does instead of swinging round to the far
  /// corner.
  (Offset corner, Offset pulled) _pose(Offset finger) {
    final w = _size.width;
    final h = _size.height;
    final bottom = _grabY >= h * 0.3;
    final away = ((w - finger.dx) / (2 * w)).clamp(0.0, 1.0);
    final bend = sin(pi * away);
    final raise = bottom ? _grabY - finger.dy : finger.dy - _grabY;
    final lift = raise.clamp(0.0, h * 0.3 * bend) + h * 0.025 * bend;
    return (Offset(w, bottom ? h : 0), Offset(finger.dx, bottom ? h - lift : lift));
  }

  CustomPainter _painter(ui.Image top, Offset finger) {
    final away = ((_size.width - finger.dx) / (2 * _size.width)).clamp(0.0, 1.0);
    final page = _Page(widget.pageColor, widget.inset);
    final ripple = _Shaders.ripple;
    if (widget.style == 'ripple' && ripple != null) {
      return _ShaderPainter(_ripple ??= ripple.fragmentShader(), page, top, _under, away, _origin);
    }
    if (widget.style == 'flip') {
      return _FlipPainter(page, top, _under, _blank.value, away);
    }
    final (corner, pulled) = _pose(finger);
    final roll = _Shaders.curl;
    if (roll != null) {
      return _RollPainter(_roll ??= roll.fragmentShader(), page, top, _under, _blank.value, corner, pulled,
          rightToLeft: widget.rightToLeft);
    }
    return _CurlPainter(
      page: page,
      top: top,
      under: _under,
      blank: _blank.value,
      edge: corner,
      finger: pulled,
      rightToLeft: widget.rightToLeft,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      _size = constraints.biggest;
      final top = _top;
      if (top == null) return const SizedBox.shrink();
      return IgnorePointer(
        child: AnimatedBuilder(
          animation: Listenable.merge([_anim, _blank, _stir]),
          builder: (context, _) {
            final t = _anim.value;
            final finger = _settling ? Offset.lerp(_from, _to, t)! : _finger;
            return CustomPaint(
              size: _size,
              painter: _painter(top, finger),
              foregroundPainter: _stir.value > 0 ? _StirPainter(_stir.value) : null,
            );
          },
        ),
      );
    });
  }
}

/// The shade a page turning back throws over the left edge before it shows.
class _StirPainter extends CustomPainter {
  _StirPainter(this.amount);

  final double amount;

  @override
  void paint(Canvas canvas, Size size) {
    final reach = size.width * 0.16;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, reach, size.height),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(reach, 0),
          [
            Colors.black.withValues(alpha: 0.28 * amount),
            Colors.black.withValues(alpha: 0.08 * amount),
            Colors.transparent,
          ],
          const [0, 0.4, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_StirPainter old) => old.amount != amount;
}

/// A picture of the page laid where the web view sits, page color around it.
class _Page {
  const _Page(this.color, this.inset);

  final Color color;
  final EdgeInsets inset;

  Rect pictureRect(Rect area) => inset.deflateRect(area);

  void paint(Canvas canvas, Rect area, ui.Image image) {
    canvas.drawRect(area, Paint()..color = color);
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(image, src, pictureRect(area), Paint()..filterQuality = FilterQuality.medium);
  }
}

/// The page folded along the line halfway between the edge being held and
/// the finger: the part beyond it flips over, showing its back.
class _CurlPainter extends CustomPainter {
  _CurlPainter({
    required this.page,
    required this.top,
    required this.under,
    required this.blank,
    required this.edge,
    required this.finger,
    required this.rightToLeft,
  });

  final _Page page;
  final ui.Image top;
  final ui.Image? under;
  final double blank;
  final Offset edge;
  final Offset finger;
  final bool rightToLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    void flip() {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }

    // Mirror the fold geometry with the binding. The picture itself must keep
    // its original orientation except for the reflection across the fold.
    void paintPage(ui.Image image) {
      canvas.save();
      if (rightToLeft) flip();
      page.paint(canvas, area, image);
      canvas.restore();
    }

    canvas.save();
    if (rightToLeft) flip();
    canvas.clipRect(area);
    final under = this.under;
    if (under != null) {
      paintPage(under);
    } else if (blank > 0) {
      canvas.drawRect(area, Paint()..color = page.color.withValues(alpha: blank));
    }

    // The page turns on its spine, so the edge in hand can't be pulled
    // further from it than the page is wide.
    final spine = Offset(0, edge.dy);
    var f = finger;
    final reach = (f - spine).distance;
    if (reach > size.width) f = spine + (f - spine) * (size.width / reach);
    final pull = edge - f;
    final length = pull.distance;
    if (length < 0.5) {
      paintPage(top);
      canvas.restore();
      return;
    }
    final n = pull / length;
    final fold = (edge + f) / 2;
    final corners = [area.topLeft, area.topRight, area.bottomRight, area.bottomLeft];
    final flat = _polygon(_side(corners, fold, n, lifted: false));
    final lifted = _polygon(_side(corners, fold, n, lifted: true));
    final mirror = _mirror(fold, n);
    final flap = lifted.transform(mirror.storage);

    // The page coming into view, darker where the lifted page still hangs
    // over it.
    canvas.save();
    canvas.clipPath(lifted);
    canvas.drawRect(
      area,
      Paint()
        ..shader = ui.Gradient.linear(fold, fold + n * min(48.0, length * 0.5 + 8), [
          Colors.black.withValues(alpha: 0.3),
          Colors.black.withValues(alpha: 0),
        ]),
    );
    canvas.restore();

    // The part still lying flat, with the shadow the flap throws on it.
    canvas.save();
    canvas.clipPath(flat);
    paintPage(top);
    canvas.drawPath(
      flap.shift(n * -3),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.restore();

    // The back of the flap: the print shows through faintly, mirrored.
    canvas.save();
    canvas.clipPath(flap);
    canvas.save();
    canvas.transform(mirror.storage);
    paintPage(top);
    canvas.restore();
    canvas.drawRect(area, Paint()..color = page.color.withValues(alpha: 0.88));
    canvas.drawRect(
      area,
      Paint()
        ..shader = ui.Gradient.linear(fold, f, [
          Colors.black.withValues(alpha: 0.16),
          Colors.black.withValues(alpha: 0),
          Colors.black.withValues(alpha: 0.05),
        ], [0, 0.4, 1]),
    );
    canvas.restore();
    canvas.restore();
  }

  /// The part of the convex polygon [points] on one side of the line through
  /// [fold] with normal [n]; [lifted] is the side [n] points to.
  static List<Offset> _side(List<Offset> points, Offset fold, Offset n, {required bool lifted}) {
    double side(Offset p) => (p.dx - fold.dx) * n.dx + (p.dy - fold.dy) * n.dy;
    bool keep(Offset p) => lifted ? side(p) > 0 : side(p) <= 0;
    final out = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final a = points[i];
      final b = points[(i + 1) % points.length];
      if (keep(a)) out.add(a);
      if (keep(a) != keep(b)) {
        final sa = side(a);
        final sb = side(b);
        out.add(Offset.lerp(a, b, sa / (sa - sb))!);
      }
    }
    return out;
  }

  static Path _polygon(List<Offset> points) {
    final path = Path();
    if (points.length >= 3) path.addPolygon(points, true);
    return path;
  }

  /// Reflection across the line through [fold] with unit normal [n].
  static Matrix4 _mirror(Offset fold, Offset n) {
    final d = 2 * (fold.dx * n.dx + fold.dy * n.dy);
    final xx = 1 - 2 * n.dx * n.dx;
    final xy = -2 * n.dx * n.dy;
    final yy = 1 - 2 * n.dy * n.dy;
    return Matrix4(xx, xy, 0, 0, xy, yy, 0, 0, 0, 0, 1, 0, d * n.dx, d * n.dy, 0, 1);
  }

  @override
  bool shouldRepaint(_CurlPainter old) => true;
}

/// Curl: a shader rolls the page over a cylinder, its [corner] drawn to
/// [pulled].
/// The roll's [axis] and [normal], worked out as if the book bound on the
/// left, for a page [width] wide. A book bound on the right mirrors them
/// across the page; the shader then reads each picture at its real place, so
/// the print keeps its orientation and shows reversed only on the page's back.
(Offset, Offset) forkFoldFacing(Offset axis, Offset normal, double width, {required bool rightToLeft}) =>
    rightToLeft ? (Offset(width - axis.dx, axis.dy), Offset(-normal.dx, normal.dy)) : (axis, normal);

class _RollPainter extends CustomPainter {
  _RollPainter(this.shader, this.page, this.top, this.under, this.blank, this.corner, this.pulled,
      {this.rightToLeft = false});

  final ui.FragmentShader shader;
  final _Page page;
  final ui.Image top;
  final ui.Image? under;
  final double blank;
  final Offset corner;
  final Offset pulled;

  /// The book binds on the right: the fold is mirrored across the page,
  /// while the pictures keep their own orientation.
  final bool rightToLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    // The page turns on its spine, so the corner can't be drawn further from
    // it than the page is wide.
    final spine = Offset(0, corner.dy);
    var f = pulled;
    final reach = (f - spine).distance;
    if (reach > size.width) f = spine + (f - spine) * (size.width / reach);
    final pull = corner - f;
    final length = pull.distance;
    if (length < 0.5) {
      page.paint(canvas, area, top);
      return;
    }
    final n = pull / length;
    // A gentle pull bends the page tightly; the roll fills out to its full
    // size as the corner comes away. The axis sits where the corner, carried
    // round the roll and laid back flat, comes to rest under the finger.
    final radius = min(size.width * 0.1, length / pi);
    final (axis, normal) = forkFoldFacing(corner - n * ((length + pi * radius) / 2), n, size.width, rightToLeft: rightToLeft);
    final rect = page.pictureRect(area);
    final c = page.color;
    final dark = c.computeLuminance() < 0.25;
    final values = [
      size.width, size.height,
      rect.left, rect.top, rect.right, rect.bottom,
      c.r, c.g, c.b, 1.0,
      axis.dx, axis.dy,
      normal.dx, normal.dy,
      radius,
      under != null ? 1.0 : 0.0,
      dark ? 1.0 : 0.0,
      ((2 * size.width - length) / (size.width * 0.25)).clamp(0.0, 1.0),
      blank,
    ];
    for (var i = 0; i < values.length; i++) {
      shader.setFloat(i, values[i]);
    }
    shader.setImageSampler(0, top);
    shader.setImageSampler(1, under ?? top);
    canvas.drawRect(area, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_RollPainter old) => true;
}

/// Flip: the page turns on its spine, the left edge, the way Play Books
/// turns it, its shape measured from Play Books held part way through a
/// turn. Side on, the paper rises out of the spine, comes over a crest and
/// slopes back down toward the free edge; while that edge is still down, the
/// rest of the page lies flat on the screen beyond it. As the page turns the
/// crest moves out and the slope steepens until the whole page has gone over
/// to the left. It is seen in perspective from above the middle of the
/// screen, so the raised part looms larger and its lines curve.
///
/// The page is drawn as a strip of narrow slices, each a flat piece of the
/// paper, so the picture is filtered as it squeezes and the light runs
/// smoothly across. [away] is how far it has gone, 1 once it has.
class _FlipPainter extends CustomPainter {
  _FlipPainter(this.page, this.top, this.under, this.blank, this.away);

  final _Page page;
  final ui.Image top;
  final ui.Image? under;
  final double blank;
  final double away;

  /// How many slices the page is cut into from spine to edge.
  static const _slices = 120;

  /// The whole page, paper and print, as one picture to cut the slices from,
  /// so they are all lit alike; kept while the same page turns.
  static ui.Image? _wholeImage;
  static ui.Image? _wholeOf;
  static Size _wholeSize = Size.zero;
  static Color? _wholeColor;
  static EdgeInsets? _wholeInset;

  /// How many of the picture's pixels make one of the page's: the whole
  /// page is drawn as finely as the picture is.
  static double _fineness(_Page page, ui.Image top, Size size) {
    final rect = page.pictureRect(Offset.zero & size);
    return rect.width > 0 ? max(1.0, top.width / rect.width) : 1.0;
  }

  /// Draws the whole page ahead of a turn, so its first frame doesn't wait
  /// on it.
  static void warm(_Page page, ui.Image top, Size size) {
    if (size.isEmpty) return;
    _wholeFor(page, top, size);
  }

  /// Lets the whole page go once turns are done with.
  static void release() {
    _wholeImage?.dispose();
    _wholeImage = null;
    _wholeOf = null;
    _wholeSize = Size.zero;
  }

  static ui.Image _wholeFor(_Page page, ui.Image top, Size size) {
    final kept = _wholeImage;
    if (kept != null &&
        identical(_wholeOf, top) &&
        _wholeSize == size &&
        _wholeColor == page.color &&
        _wholeInset == page.inset) {
      return kept;
    }
    final k = _fineness(page, top, size);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(k);
    page.paint(canvas, Offset.zero & size, top);
    final picture = recorder.endRecording();
    final made = picture.toImageSync((size.width * k).ceil(), (size.height * k).ceil());
    picture.dispose();
    kept?.dispose();
    _wholeImage = made;
    _wholeOf = top;
    _wholeSize = size;
    _wholeColor = page.color;
    _wholeInset = page.inset;
    return made;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    final w = size.width;
    final h = size.height;
    // The page has gone over once the finger has come 0.84 of the way
    // across, so the whole turn is spent on that.
    final a = away.clamp(0.0, 1.0) * 0.84;
    if (a <= 0.001) {
      page.paint(canvas, area, top);
      return;
    }
    canvas.save();
    canvas.clipRect(area);
    final under = this.under;
    if (under != null) {
      page.paint(canvas, area, under);
    } else if (blank > 0) {
      canvas.drawRect(area, Paint()..color = page.color.withValues(alpha: blank));
    }

    // Side on, the paper u from the spine runs at angle
    // -fall + (rise + fall) * exp(-pow(u / reach, 2)) to the screen. The
    // squared distance fits the crest in Play Books' traced text lines.
    // The paper lies flat wherever it would go below the screen.
    final (rise, fall, reach) = _shape(a);
    final cx = w / 2;
    final cy = h / 2;
    // The eye is 2.14 page widths above the screen, as measured.
    final eye = w * 2.14;
    final du = w / _slices;
    final xs = List<double>.filled(_slices + 1, 0);
    final scales = List<double>.filled(_slices + 1, 1);
    final angles = List<double>.filled(_slices + 1, 0);
    final heights = List<double>.filled(_slices + 1, 0);
    final across = List<double>.filled(_slices + 1, 0);
    var x = 0.0;
    var z = 0.0;
    double angleAt(double u) {
      final t = u / (reach * w);
      return -fall + (rise + fall) * exp(-t * t);
    }
    angles[0] = angleAt(0);
    for (var i = 0; i < _slices; i++) {
      var phi = angleAt((i + 0.5) * du);
      var nx = x + du * cos(phi);
      var nz = z + du * sin(phi);
      if (nz <= 0 && phi <= 0) {
        phi = 0;
        nx = x + du;
        nz = 0;
      }
      x = nx;
      z = nz;
      across[i + 1] = x;
      final s = eye / max(eye - z, 1.0);
      xs[i + 1] = cx + (x - cx) * s;
      scales[i + 1] = s;
      heights[i + 1] = z;
      angles[i + 1] = nz <= 0 ? 0 : angleAt((i + 1) * du);
    }

    // The next page in the page's shadow, darkest beside its free edge.
    final shadow = (a * 8).clamp(0.0, 1.0) * ((0.83 - a) * 12).clamp(0.0, 1.0);
    final edge = xs[_slices];
    if (shadow > 0 && edge < w) {
      final reachOut = w * 0.27;
      canvas.drawRect(
        Rect.fromLTRB(max(edge, 0), 0, w, h),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(edge, 0),
            Offset(edge + reachOut, 0),
            [
              Colors.black.withValues(alpha: 0.6 * shadow),
              Colors.black.withValues(alpha: 0.22 * shadow),
              Colors.black.withValues(alpha: 0.05 * shadow),
              Colors.transparent,
            ],
            const [0, 0.33, 0.66, 1],
          ),
      );
    }

    // The slices whose print faces the eye, farthest first so the nearer
    // paper covers it where the page folds over itself.
    final order = <int>[];
    for (var i = 0; i < _slices; i++) {
      final mid = (i + 0.5) * du;
      final phi = (heights[i] <= 0 && heights[i + 1] <= 0) ? 0.0 : angleAt(mid);
      final midX = (across[i] + across[i + 1]) / 2;
      final midZ = (heights[i] + heights[i + 1]) / 2;
      final faces = (eye - midZ) * cos(phi) > (cx - midX) * sin(phi);
      if (!faces || xs[i + 1] <= xs[i]) continue;
      if (xs[i + 1] < 0 || xs[i] > w) continue;
      order.add(i);
    }
    order.sort((p, q) => (heights[p] + heights[p + 1]).compareTo(heights[q] + heights[q + 1]));
    final positions = Float32List(order.length * 12);
    final coords = Float32List(order.length * 12);
    final colors = Int32List(order.length * 6);
    var k = 0;
    var c = 0;
    int light(int i) {
      // Lit from the eye: a little dimmer where the paper turns away.
      final l = (0.9 + 0.1 * cos(angles[i]).clamp(0.0, 1.0)) * 255;
      final v = l.round().clamp(0, 255);
      return 0xFF000000 | (v << 16) | (v << 8) | v;
    }
    for (final i in order) {
      final j = i + 1;
      final topI = cy - cy * scales[i], botI = cy + (h - cy) * scales[i];
      final topJ = cy - cy * scales[j], botJ = cy + (h - cy) * scales[j];
      final u0 = i * du, u1 = j * du;
      for (final (px, py, tx, ty) in [
        (xs[i], topI, u0, 0.0),
        (xs[j], topJ, u1, 0.0),
        (xs[i], botI, u0, h),
        (xs[j], topJ, u1, 0.0),
        (xs[j], botJ, u1, h),
        (xs[i], botI, u0, h),
      ]) {
        positions[k] = px;
        positions[k + 1] = py;
        coords[k] = tx;
        coords[k + 1] = ty;
        k += 2;
      }
      final li = light(i), lj = light(j);
      colors.setAll(c, [li, lj, li, lj, lj, li]);
      c += 6;
    }
    if (order.isNotEmpty) {
      final vertices = ui.Vertices.raw(
        VertexMode.triangles,
        positions,
        textureCoordinates: coords,
        colors: colors,
      );
      // The canvas keeps what it needs of the shader; left to the collector,
      // one per frame each held a whole page of graphics memory.
      final shader = ImageShader(
        _wholeFor(page, top, size),
        TileMode.clamp,
        TileMode.clamp,
        (Matrix4.identity()..scaleByDouble(1 / _fineness(page, top, size), 1 / _fineness(page, top, size), 1, 1)).storage,
        filterQuality: FilterQuality.medium,
      );
      canvas.drawVertices(vertices, BlendMode.modulate, Paint()..shader = shader);
      shader.dispose();
      vertices.dispose();
    }
    canvas.restore();
  }

  /// The page's shape side on, fitted to text lines traced in Play Books
  /// held part way through a turn, including which paper columns appear at
  /// which screen columns. Each row gives how far the finger moved across,
  /// the spine and falling angles in degrees, and the bend's reach in page
  /// widths. The squared exponential gives the lines their raised crest.
  /// The last three measured falls share 32 degrees to smooth the turn and
  /// constrain the last frame, whose print survives in only one column.
  /// Past 0.74 the last measured trend carries on to 0.82, where the page
  /// has gone; the last row only gives the end of the turn (at most 0.84)
  /// somewhere to head.
  static const _measured = [
    (0.0, 0.0, 0.0, 0.08),
    (0.074405, 21.406, 5.656, 0.168427),
    (0.186012, 46.903, 15.558, 0.215714),
    (0.297619, 104.146, 24.319, 0.261241),
    (0.409226, 132.151, 30.322, 0.330109),
    (0.520833, 150.812, 32.0, 0.389715),
    (0.632440, 169.194, 32.0, 0.470689),
    (0.744048, 178.442, 32.0, 0.549084),
    (0.82, 184.736, 32.0, 0.602435),
    (0.87, 235.0, 170.0, 1.1),
  ];

  /// The rise and fall in radians and the reach in page widths at [a].
  static (double, double, double) _shape(double a) {
    for (var i = 1; i < _measured.length; i++) {
      final (a1, rise1, fall1, reach1) = _measured[i];
      if (a > a1) continue;
      final (a0, rise0, fall0, reach0) = _measured[i - 1];
      final k = (a - a0) / (a1 - a0);
      double mix(double p, double q) => p + (q - p) * k;
      return (mix(rise0, rise1) * pi / 180, mix(fall0, fall1) * pi / 180, mix(reach0, reach1));
    }
    final (_, rise, fall, reach) = _measured.last;
    return (rise * pi / 180, fall * pi / 180, reach);
  }

  @override
  bool shouldRepaint(_FlipPainter old) => true;
}

/// Ripple: a shader blends the two pages, starting at [origin].
class _ShaderPainter extends CustomPainter {
  _ShaderPainter(this.shader, this.page, this.top, this.under, this.away, this.origin);

  final ui.FragmentShader shader;
  final _Page page;
  final ui.Image top;
  final ui.Image? under;
  final double away;
  final Offset origin;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    final rect = page.pictureRect(area);
    final values = [
      size.width, size.height,
      rect.left, rect.top, rect.right, rect.bottom,
      page.color.r, page.color.g, page.color.b, 1.0,
      origin.dx, origin.dy,
      away,
      under != null ? 1.0 : 0.0,
    ];
    for (var i = 0; i < values.length; i++) {
      shader.setFloat(i, values[i]);
    }
    shader.setImageSampler(0, top);
    shader.setImageSampler(1, under ?? top);
    canvas.drawRect(area, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_ShaderPainter old) => true;
}
