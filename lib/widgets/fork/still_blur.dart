import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A blurred [child], blurred once and then drawn as a picture.
///
/// Flutter's renderer on Android (Impeller) keeps no cache of filtered
/// layers, so an [ImageFiltered] blur runs again on every frame the screen
/// draws: a Now Playing card being swiped, a sheet sliding up, or a still
/// screen whose scrubber is animating. This blurs the child into an image the
/// first time it paints, and again only when the child itself changes (a
/// cover finishing loading or fading in) or its size settles on a new one.
/// The image is kept at half the screen's resolution, which a blur this
/// strong can't tell apart.
class StillBlur extends SingleChildRenderObjectWidget {
  final double sigma;
  final TileMode tileMode;

  const StillBlur({
    super.key,
    required this.sigma,
    this.tileMode = TileMode.clamp,
    required super.child,
  });

  @override
  RenderStillBlur createRenderObject(BuildContext context) => RenderStillBlur(
        sigma: sigma,
        tileMode: tileMode,
        pixelRatio: MediaQuery.devicePixelRatioOf(context) / 2,
      );

  @override
  void updateRenderObject(BuildContext context, RenderStillBlur renderObject) {
    renderObject
      ..sigma = sigma
      ..tileMode = tileMode
      ..pixelRatio = MediaQuery.devicePixelRatioOf(context) / 2;
  }
}

class RenderStillBlur extends RenderProxyBox {
  RenderStillBlur({
    required double sigma,
    required TileMode tileMode,
    required double pixelRatio,
  })  : _sigma = sigma,
        _tileMode = tileMode,
        _pixelRatio = pixelRatio;

  /// How long the size must hold still before a resized blur is redone.
  static const settleDelay = Duration(milliseconds: 120);

  double _sigma;
  set sigma(double v) {
    if (v == _sigma) return;
    _sigma = v;
    markNeedsPaint();
  }

  TileMode _tileMode;
  set tileMode(TileMode v) {
    if (v == _tileMode) return;
    _tileMode = v;
    markNeedsPaint();
  }

  double _pixelRatio;
  set pixelRatio(double v) {
    if (v == _pixelRatio) return;
    _pixelRatio = v;
    markNeedsPaint();
  }

  /// How many times the child has been blurred into a picture.
  @visibleForTesting
  int rasterCount = 0;

  ui.Image? _raster;
  Size? _rasterSize;

  // The layers the child painted into for the current picture, kept and
  // attached so that parts of the child with their own layers (a cover
  // fading in, a repaint boundary) keep updating them. Those updates never
  // reach [markNeedsPaint] here, so after each frame the layers are compared
  // with how they looked when the picture was taken, and a change redoes it.
  final _root = LayerHandle<OffsetLayer>();
  List<Object>? _rootLook;
  bool _watching = false;
  Timer? _settle;

  void _drop() {
    _raster?.dispose();
    _raster = null;
    _rasterSize = null;
    _settle?.cancel();
    _settle = null;
    _rootLook = null;
    final root = _root.layer;
    if (root != null && root.attached) root.detach();
    _root.layer = null;
  }

  // Reached when this or anything under it needs painting again, but not
  // when an ancestor repaints (a scroll, a page moving): only then is the
  // blurred picture still good. Laying out also lands here, for this and
  // everything under it, so a size change alone would redo the blur every
  // frame of a resize; that case is left to [paint] instead.
  @override
  void markNeedsPaint() {
    if (_inLayout) {
      _laidOut = true;
    } else {
      _drop();
    }
    super.markNeedsPaint();
  }

  bool _inLayout = false;
  bool _laidOut = false;

  @override
  void layout(Constraints constraints, {bool parentUsesSize = false}) {
    _inLayout = true;
    try {
      super.layout(constraints, parentUsesSize: parentUsesSize);
    } finally {
      _inLayout = false;
    }
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  @override
  void detach() {
    _drop();
    super.detach();
  }

  // Which layers there are and the settings a layer of its own can change
  // without painting again: its place and its opacity.
  static List<Object> _look(Layer layer) {
    final out = <Object>[];
    void visit(Layer l) {
      out.add(identityHashCode(l));
      if (l is OffsetLayer) out.add(l.offset);
      if (l is OpacityLayer) out.add(l.alpha ?? 255);
      if (l is ContainerLayer) {
        for (Layer? c = l.firstChild; c != null; c = c.nextSibling) {
          visit(c);
        }
      }
    }

    visit(layer);
    return out;
  }

  void _watch() {
    if (_watching) return;
    _watching = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _watching = false;
      final root = _root.layer;
      final look = _rootLook;
      if (!attached || root == null || look == null) return;
      if (!listEquals(_look(root), look)) {
        markNeedsPaint();
      } else {
        _watch();
      }
    });
  }

  void _blurOnce() {
    final root = OffsetLayer();
    final filter = ImageFilterLayer(
      imageFilter: ui.ImageFilter.blur(
          sigmaX: _sigma, sigmaY: _sigma, tileMode: _tileMode),
    );
    final offscreen = PaintingContext(root, Offset.zero & size);
    offscreen.pushLayer(
      filter,
      (context, offset) => context.paintChild(child!, offset),
      Offset.zero,
    );
    // ignore: invalid_use_of_protected_member
    offscreen.stopRecordingIfNeeded();
    _raster = root.toImageSync(Offset.zero & size, pixelRatio: _pixelRatio);
    _rasterSize = size;
    rasterCount++;
    // A child that only drew pictures can't change without telling us.
    var ownLayers = false;
    for (Layer? c = filter.firstChild; c != null; c = c.nextSibling) {
      if (c is! PictureLayer) ownLayers = true;
    }
    _root.layer = root;
    if (!ownLayers) {
      _root.layer = null; // frees the layers
      return;
    }
    root.attach(this);
    _rootLook = _look(root);
    _watch();
  }

  void _onSettled() {
    _settle = null;
    if (attached && hasSize && _rasterSize != size) markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || size.isEmpty) return;
    // Laid out again at the same size: the child may have moved inside.
    if (_laidOut && _rasterSize == size) _drop();
    _laidOut = false;
    if (_raster == null) _blurOnce();
    final image = _raster!;
    final whole =
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    var src = whole;
    if (_rasterSize != size) {
      // Resizing (a sheet being dragged): stretch the picture to cover the
      // new size, which a blur this strong hides, and blur again only once
      // the size holds still, instead of on every frame of the drag.
      final fitted = applyBoxFit(BoxFit.cover, whole.size, size);
      src = Alignment.center.inscribe(fitted.source, whole);
      _settle?.cancel();
      _settle = Timer(settleDelay, _onSettled);
    }
    context.canvas.drawImageRect(
      image,
      src,
      offset & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }
}
