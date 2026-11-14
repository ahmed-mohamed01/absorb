
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Single-line text and icons for cover grids that lay their text out once.
///
/// A fling builds a new row of tiles every few frames, and measuring each
/// row's titles, authors and badge glyphs was the largest share of that frame
/// on a 120 Hz phone. The laid-out text is kept by what it says, how it looks
/// and how wide it may be, so a tile scrolling back in draws it without
/// measuring again and a badge glyph is measured once for the whole grid.

/// Laid-out text, shared by every widget showing the same thing at the same
/// size. Painting a [TextPainter] doesn't change it, so one can serve many.
class _LaidOutText {
  _LaidOutText._();

  static const _capacity = 1500;
  static final _cache = <Object, TextPainter>{}; // insertion-ordered: oldest first

  static TextPainter get({
    required String text,
    required TextStyle style,
    required TextScaler textScaler,
    required TextDirection textDirection,
    required TextHeightBehavior? textHeightBehavior,
    required Locale? locale,
    required double minWidth,
    required double maxWidth,
    required bool ellipsize,
  }) {
    final key = (text, style, textScaler, textDirection, textHeightBehavior,
        locale, minWidth, maxWidth, ellipsize);
    final hit = _cache.remove(key);
    if (hit != null) return _cache[key] = hit;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
      textHeightBehavior: textHeightBehavior,
      locale: locale,
      maxLines: ellipsize ? 1 : null,
      ellipsis: ellipsize ? '…' : null,
    )..layout(minWidth: minWidth, maxWidth: maxWidth);
    _cache[key] = painter;
    // Evicted painters are left to the garbage collector rather than
    // disposed: a tile still on screen may be painting one.
    if (_cache.length > _capacity) _cache.remove(_cache.keys.first);
    return painter;
  }
}

/// A one-line, ellipsized [Text] whose layout is cached. Draws the same as
/// `Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)`.
class CachedLineText extends LeafRenderObjectWidget {
  final String text;
  final TextStyle? style;

  const CachedLineText(this.text, {super.key, this.style});

  @override
  RenderObject createRenderObject(BuildContext context) {
    final d = _Resolved.of(context, style);
    return RenderCachedText(
      text: text,
      style: d.style,
      textScaler: d.scaler,
      textDirection: Directionality.of(context),
      textHeightBehavior: d.heightBehavior,
      locale: style?.locale ?? Localizations.maybeLocaleOf(context),
      ellipsize: true,
      semanticsLabel: text,
    );
  }

  @override
  void updateRenderObject(BuildContext context, RenderCachedText renderObject) {
    final d = _Resolved.of(context, style);
    renderObject
      ..text = text
      ..style = d.style
      ..textScaler = d.scaler
      ..textDirection = Directionality.of(context)
      ..textHeightBehavior = d.heightBehavior
      ..locale = style?.locale ?? Localizations.maybeLocaleOf(context)
      ..semanticsLabel = text;
  }
}

class _Resolved {
  final TextStyle style;
  final TextScaler scaler;
  final TextHeightBehavior? heightBehavior;
  const _Resolved(this.style, this.scaler, this.heightBehavior);

  // The same resolution Text does: merge into the inherited style, honour
  // the accessibility bold-text setting and the system text scale.
  static _Resolved of(BuildContext context, TextStyle? style) {
    final inherited = DefaultTextStyle.of(context);
    var effective = style == null || style.inherit
        ? inherited.style.merge(style)
        : style;
    if (MediaQuery.boldTextOf(context)) {
      effective = effective.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    return _Resolved(
      effective,
      MediaQuery.textScalerOf(context),
      inherited.textHeightBehavior ?? DefaultTextHeightBehavior.maybeOf(context),
    );
  }
}

/// An [Icon] whose glyph layout is cached. Draws the same as
/// `Icon(icon, size: size, color: color)` with no theme fill or weight.
class CachedIcon extends LeafRenderObjectWidget {
  final IconData icon;
  final double size;
  final Color color;

  const CachedIcon(this.icon, {super.key, required this.size, required this.color});

  TextStyle get _style => TextStyle(
        inherit: false,
        color: color,
        fontSize: size,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontFamilyFallback: icon.fontFamilyFallback,
        height: 1.0,
        leadingDistribution: TextLeadingDistribution.even,
      );

  @override
  RenderObject createRenderObject(BuildContext context) => RenderCachedText(
        text: String.fromCharCode(icon.codePoint),
        style: _style,
        textScaler: TextScaler.noScaling,
        textDirection: Directionality.of(context),
        textHeightBehavior: null,
        locale: null,
        ellipsize: false,
        fixedSize: size,
      );

  @override
  void updateRenderObject(BuildContext context, RenderCachedText renderObject) {
    renderObject
      ..text = String.fromCharCode(icon.codePoint)
      ..style = _style
      ..textDirection = Directionality.of(context)
      ..fixedSize = size;
  }
}

class RenderCachedText extends RenderBox {
  RenderCachedText({
    required String text,
    required TextStyle style,
    required TextScaler textScaler,
    required TextDirection textDirection,
    required TextHeightBehavior? textHeightBehavior,
    required Locale? locale,
    required this.ellipsize,
    double? fixedSize,
    String? semanticsLabel,
  })  : _text = text,
        _style = style,
        _textScaler = textScaler,
        _textDirection = textDirection,
        _textHeightBehavior = textHeightBehavior,
        _locale = locale,
        _fixedSize = fixedSize,
        _semanticsLabel = semanticsLabel;

  final bool ellipsize;
  TextPainter? _painter;

  String _text;
  set text(String v) {
    if (v == _text) return;
    _text = v;
    markNeedsLayout();
  }

  TextStyle _style;
  set style(TextStyle v) {
    if (v == _style) return;
    _style = v;
    markNeedsLayout();
  }

  TextScaler _textScaler;
  set textScaler(TextScaler v) {
    if (v == _textScaler) return;
    _textScaler = v;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection v) {
    if (v == _textDirection) return;
    _textDirection = v;
    markNeedsLayout();
  }

  TextHeightBehavior? _textHeightBehavior;
  set textHeightBehavior(TextHeightBehavior? v) {
    if (v == _textHeightBehavior) return;
    _textHeightBehavior = v;
    markNeedsLayout();
  }

  Locale? _locale;
  set locale(Locale? v) {
    if (v == _locale) return;
    _locale = v;
    markNeedsLayout();
  }

  // Icons sit centred in a square of their size, as Icon's SizedBox does.
  double? _fixedSize;
  set fixedSize(double? v) {
    if (v == _fixedSize) return;
    _fixedSize = v;
    markNeedsLayout();
  }

  String? _semanticsLabel;
  set semanticsLabel(String? v) {
    if (v == _semanticsLabel) return;
    _semanticsLabel = v;
    markNeedsSemanticsUpdate();
  }

  TextPainter _layoutFor(double minWidth, double maxWidth) => _LaidOutText.get(
        text: _text,
        style: _style,
        textScaler: _textScaler,
        textDirection: _textDirection,
        textHeightBehavior: _textHeightBehavior,
        locale: _locale,
        minWidth: minWidth,
        maxWidth: maxWidth,
        ellipsize: ellipsize,
      );

  @override
  void performLayout() {
    final fixed = _fixedSize;
    if (fixed != null) {
      _painter = _layoutFor(0, double.infinity);
      size = constraints.constrain(Size(fixed, fixed));
      return;
    }
    final p = _painter = _layoutFor(constraints.minWidth,
        ellipsize ? constraints.maxWidth : double.infinity);
    size = constraints.constrain(p.size);
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _fixedSize ?? _layoutFor(0, double.infinity).minIntrinsicWidth;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _fixedSize ?? _layoutFor(0, double.infinity).maxIntrinsicWidth;

  @override
  double computeMinIntrinsicHeight(double width) =>
      _fixedSize ?? _layoutFor(0, width).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _fixedSize ?? _layoutFor(0, width).height;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final fixed = _fixedSize;
    if (fixed != null) return constraints.constrain(Size(fixed, fixed));
    return constraints.constrain(_layoutFor(constraints.minWidth,
            ellipsize ? constraints.maxWidth : double.infinity)
        .size);
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      _painter?.computeDistanceToActualBaseline(baseline);

  @override
  void paint(PaintingContext context, Offset offset) {
    final p = _painter;
    if (p == null) return;
    final at = _fixedSize == null
        ? offset
        : offset +
            Offset((size.width - p.width) / 2, (size.height - p.height) / 2);
    // Text clipped to its box like RenderParagraph's ellipsis overflow.
    if (p.width > size.width || p.height > size.height) {
      context.canvas
        ..save()
        ..clipRect(offset & size);
      p.paint(context.canvas, at);
      context.canvas.restore();
    } else {
      p.paint(context.canvas, at);
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final label = _semanticsLabel;
    if (label == null) return;
    // No semantic boundary: the label merges into the tile's node, so
    // TalkBack reads a tile's title and author as one item.
    config
      ..label = label
      ..textDirection = _textDirection;
  }
}
