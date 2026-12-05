import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/fork/display_text.dart';
import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/star_map.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import 'constellations_linked_text.dart';

const _kHelp = 'Tap a star to see its ties. Pinch to zoom, drag to move.';
const _kOpen = 'Open';
const _kShowTies = 'Show ties';
const _kClear = 'Clear';
const _kPeople = 'People';
const _kPlaces = 'Places';
const _kTerms = 'Terms';
const _kTie = 'Tie';
const _kTogether = 'Often together';
const _kThrough = 'Through a tie';
const _kTieCount = 'tie';
const _kTiesCount = 'ties';
const _kTogetherCount = 'together';
const _kMaxScale = 6.0;
const _kZoomIn = 'Zoom in';
const _kZoomOut = 'Zoom out';

// Each button press zooms by this much, about the middle of the map.
const _kZoomStep = 1.25;

// A tap this close to a star, on screen, picks it.
const _kHitRadius = 24.0;

// BookOrbit draws its map 820 wide and lets the page shrink it; lines here
// shrink the same way on a narrow map, never below half.
const _kBookOrbitWidth = 820.0;

/// Zooming to fit a picked web stops here, so one star is not blown up.
const double kFitMaxScale = 4;

const _kFitPadding = 28.0;

// A web smaller than this, in map pixels, is fitted as if this big, so a
// star with few or no ties keeps some of the map around it.
const _kFitMinSpan = 180.0;
const _kMove = Duration(milliseconds: 380);
const _kMapTop = 8.0;

/// The zoom that shows the stars in [box] (map pixels) as large as they fit
/// in [view], centred, between 1x and [kFitMaxScale]; any zoom between, not
/// steps. [labelRoom] is screen room kept on the right for names, which
/// keep their size on screen. At 1x it is the whole map.
Matrix4 fitWeb(Rect box, Size view, {double labelRoom = 0}) {
  final width = view.width - 2 * _kFitPadding - labelRoom;
  final height = view.height - 2 * _kFitPadding;
  final scale = math
      .min(
        width / math.max(box.width, _kFitMinSpan),
        height / math.max(box.height, _kFitMinSpan),
      )
      .clamp(1.0, kFitMaxScale);
  if (scale <= 1.0) return Matrix4.identity();
  final centre = box.center;
  return Matrix4.translationValues(
    (view.width - labelRoom) / 2 - centre.dx * scale,
    view.height / 2 - centre.dy * scale,
    0,
  )..multiply(Matrix4.diagonal3Values(scale, scale, 1));
}

String _kindLabel(GuideTab tab) => switch (tab) {
  GuideTab.people => 'Person',
  GuideTab.places => 'Place',
  GuideTab.terms => 'Term',
};

/// The colours BookOrbit's web map gives people, places and terms: its star-highlight, info and muted-foreground, light and dark.
Color starMapColor(GuideTab tab, ColorScheme cs) {
  final dark = cs.brightness == Brightness.dark;
  return switch (tab) {
    GuideTab.people => Color(dark ? 0xFFEDC812 : 0xFFDDA900),
    GuideTab.places => Color(dark ? 0xFF6FA7EE : 0xFF3D73B6),
    GuideTab.terms => Color(dark ? 0xFFA7A6A6 : 0xFF696969),
  };
}

/// The whole web so far: the most important stars, solid ties, dashed
/// often-together lines. Pinch zooms and drag pans; names keep their size
/// on screen while the stars spread, so more of them fit as you zoom in.
/// A tapped star lights its neighbours and shows a card to open it.
class ConstellationsStarMap extends StatefulWidget {
  const ConstellationsStarMap({
    super.key,
    required this.view,
    required this.chronicle,
    required this.onOpenEntity,
    required this.onShowTies,
    this.controller,
  });

  final GuideView view;
  final Map<String, ChronicleView> chronicle;
  final void Function(String entityKey) onOpenEntity;
  final void Function(String entityKey) onShowTies;

  /// The sheet's controller. The card's text takes it, so a drag there
  /// grows the sheet as a list does; the map keeps its drags for panning.
  final ScrollController? controller;

  @override
  State<ConstellationsStarMap> createState() => ConstellationsStarMapState();
}

class ConstellationsStarMapState extends State<ConstellationsStarMap>
    with SingleTickerProviderStateMixin {
  final _zoom = TransformationController();

  /// Moves a picked web's stars apart and zooms to it, together.
  late final _move = AnimationController(vsync: this, duration: _kMove)
    ..addListener(_moving);
  Map<String, MapPoint> _from = const {};
  Map<String, MapPoint> _to = const {};
  Matrix4? _zoomFrom;
  Matrix4? _zoomTo;
  Size _size = Size.zero;

  /// How far the page under the map has scrolled; the map moves with it.
  double _scroll = 0;
  late StarMap _map;
  String? _selected;
  Set<String> _near = const {};
  List<MapEdge> _second = const [];
  final _labels = <String, TextPainter>{};
  TextStyle? _labelStyle;

  @override
  void initState() {
    super.initState();
    _buildMap();
  }

  @override
  void didUpdateWidget(ConstellationsStarMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.view != widget.view ||
        oldWidget.chronicle != widget.chronicle) {
      _buildMap();
      if (_selected != null && !_map.byKey.containsKey(_selected)) {
        _selected = null;
      }
      _light(_selected);
      _from = _to = _spread(_selected);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      fontSize: 11.5,
      color: Theme.of(context).colorScheme.onSurface,
    );
    if (style != _labelStyle) {
      _labelStyle = style;
      _clearLabels();
    }
  }

  @override
  void dispose() {
    _move.dispose();
    _zoom.dispose();
    _clearLabels();
    super.dispose();
  }

  void _clearLabels() {
    for (final painter in _labels.values) {
      painter.dispose();
    }
    _labels.clear();
  }

  void _buildMap() {
    _map = buildStarMap((
      view: widget.view,
      chronicle: widget.chronicle,
      currentUnit: null,
    ));
    _clearLabels();
  }

  void _light(String? key) {
    _near = _neighbours(key);
    _second = key == null ? const [] : secondTies(_map, key);
  }

  Set<String> _neighbours(String? key) {
    if (key == null) return const {};
    return {
      key,
      for (final edge in [..._map.ties, ..._map.links])
        if (edgeTouches(edge, key)) ...[edge.a.entity.key, edge.b.entity.key],
    };
  }

  /// Picks [key] when the map shows it; false when it is not among the
  /// stars.
  bool pick(String key) {
    if (!_map.byKey.containsKey(key)) return false;
    setState(() {
      _selected = key;
      _light(key);
    });
    _moveTo(key);
    return true;
  }

  void _select(String? key) {
    setState(() {
      _selected = key == _selected ? null : key;
      _light(_selected);
    });
    _moveTo(_selected);
  }

  Map<String, MapPoint> _spread(String? key) => key == null
      ? const {}
      : spreadWeb(
          _map,
          key,
          {..._near, for (final e in _second) e.b.entity.key},
          via: {for (final e in _second) e.b.entity.key: e.a.entity.key},
        );

  /// Where [star] is drawn now, partway along its move.
  MapPoint _where(MapStar star) {
    final key = star.entity.key;
    final home = (x: star.x, y: star.y);
    final a = _from[key] ?? home;
    final b = _to[key] ?? home;
    final t = Curves.easeOutCubic.transform(_move.value);
    return (x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t);
  }

  /// Spreads [key]'s web and zooms to fit it; with nothing picked, the
  /// stars go home and the whole map shows.
  void _moveTo(String? key) {
    _from = {
      for (final k in {..._from.keys, ..._to.keys})
        if (_map.byKey[k] case final star?) k: _where(star),
    };
    _to = _spread(key);
    _zoomFrom = _zoom.value.clone();
    _zoomTo = _size.isEmpty
        ? null
        : key == null
        ? Matrix4.identity()
        : fitWeb(_webBox(), _size, labelRoom: _labelRoom());
    _move.forward(from: 0);
  }

  /// The picked web's stars on the map, in pixels.
  Rect _webBox() {
    Rect? box;
    for (final MapEntry(:key, :value) in _to.entries) {
      final star = _map.byKey[key]!;
      final r = Rect.fromCircle(
        center: Offset(value.x * _size.width, value.y * _size.height),
        radius: star.radius,
      );
      box = box?.expandToInclude(r) ?? r;
    }
    return box ?? Offset.zero & _size;
  }

  /// Screen room for the web's longest name beside its star.
  double _labelRoom() {
    var room = 0.0;
    for (final key in _to.keys) {
      final star = _map.byKey[key]!;
      room = math.max(room, _label(star).width + star.radius + 5);
    }
    return math.min(room, 150);
  }

  void _moving() {
    final from = _zoomFrom;
    final to = _zoomTo;
    if (from == null || to == null) return;
    _zoom.value = Matrix4Tween(
      begin: from,
      end: to,
    ).transform(Curves.easeOutCubic.transform(_move.value));
  }

  /// A pinch or drag takes the zoom back from a running fit.
  void _userZooms() => _zoomFrom = _zoomTo = null;

  TextPainter _label(MapStar star) => _labels.putIfAbsent(
    star.entity.key,
    () => TextPainter(
      text: TextSpan(text: star.entity.label, style: _labelStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 140),
  );

  void _tap(TapUpDetails details, Size size) {
    final scale = _zoom.value.getMaxScaleOnAxis();
    final at = details.localPosition;
    MapStar? best;
    var bestDistance = _kHitRadius / scale;
    for (final star in _map.stars) {
      final p = _where(star);
      final d = (Offset(p.x * size.width, p.y * size.height) - at).distance;
      if (d <= bestDistance) {
        best = star;
        bestDistance = d;
      }
    }
    _select(best?.entity.key);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, outer) {
        // Room for the legend and the start of the card below the map; the
        // rest of the card is a scroll away.
        final mapHeight = math.max(
          160.0,
          math.min(outer.maxHeight * 0.64, outer.maxHeight - 120),
        );
        return ClipRect(
          child: Stack(
            children: [
              // Metrics too: a shorter card pulls the page back without a
              // scroll event, and the map has to follow it.
              NotificationListener<ScrollMetricsNotification>(
                onNotification: (n) => _follow(n.depth, n.metrics),
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) => _follow(n.depth, n.metrics),
                  child: CustomScrollView(
                    controller: widget.controller,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(height: _kMapTop + mapHeight),
                            _legend(theme),
                            _card(theme),
                            SizedBox(
                              height: MediaQuery.paddingOf(context).bottom + 24,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Over the scroll view, so its drags pan the map instead of
              // the page, and moved up as the page scrolls.
              Positioned(
                left: 16,
                right: 16,
                top: _kMapTop - _scroll,
                height: mapHeight,
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    // BookOrbit's map sits on near black, or on light grey.
                    color: cs.brightness == Brightness.dark
                        ? cs.surfaceContainerLowest
                        : cs.surfaceContainerHigh,
                    border: Border.all(color: cs.outlineVariant),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final size = Size(box.maxWidth, box.maxHeight);
                      _size = size;
                      return Stack(
                        children: [
                          Positioned.fill(
                            child: InteractiveViewer(
                              transformationController: _zoom,
                              onInteractionStart: (_) => _userZooms(),
                              maxScale: _kMaxScale,
                              boundaryMargin: const EdgeInsets.all(48),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapUp: (d) => _tap(d, size),
                                child: Semantics(
                                  label: '${_map.stars.length} stars',
                                  child: CustomPaint(
                                    size: size,
                                    painter: _StarMapPainter(
                                      map: _map,
                                      zoom: _zoom,
                                      motion: _move,
                                      where: _where,
                                      selected: _selected,
                                      near: _near,
                                      second: _second,
                                      label: _label,
                                      cs: cs,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 6,
                            right: 6,
                            child: _zoomButtons(cs, size),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  bool _follow(int depth, ScrollMetrics metrics) {
    if (depth == 0 && metrics.axis == Axis.vertical) {
      final at = math.max(0.0, metrics.pixels);
      if (at != _scroll) setState(() => _scroll = at);
    }
    return false;
  }

  /// For a mouse, the emulator, or anyone who'd rather not pinch.
  Widget _zoomButtons(ColorScheme cs, Size size) {
    return ListenableBuilder(
      listenable: _zoom,
      builder: (context, _) {
        final scale = _zoom.value.getMaxScaleOnAxis();
        Widget button(String tip, IconData icon, double factor, bool can) =>
            IconButton(
              tooltip: tip,
              visualDensity: VisualDensity.compact,
              icon: Icon(icon, size: 20),
              onPressed: can ? () => _zoomBy(factor, size) : null,
            );
        return DecoratedBox(
          decoration: BoxDecoration(
            color: cs.surface.withValues(alpha: 0.9),
            border: Border.all(color: cs.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              button(
                _kZoomIn,
                Icons.add,
                _kZoomStep,
                scale < _kMaxScale - 0.01,
              ),
              button(_kZoomOut, Icons.remove, 1 / _kZoomStep, scale > 1.01),
            ],
          ),
        );
      },
    );
  }

  /// Zooms about the middle of what is on screen, kept within 1x and the
  /// maximum, and back to the whole map at 1x.
  void _zoomBy(double factor, Size size) {
    _userZooms();
    final current = _zoom.value.getMaxScaleOnAxis();
    final target = (current * factor).clamp(1.0, _kMaxScale);
    if (target <= 1.0) {
      _zoom.value = Matrix4.identity();
      return;
    }
    final f = target / current;
    final mid = _zoom.toScene(size.center(Offset.zero));
    _zoom.value = _zoom.value.clone()
      ..multiply(Matrix4.translationValues(mid.dx, mid.dy, 0))
      ..multiply(Matrix4.diagonal3Values(f, f, 1))
      ..multiply(Matrix4.translationValues(-mid.dx, -mid.dy, 0));
  }

  Widget _legend(ThemeData theme) {
    final cs = theme.colorScheme;
    final style = theme.textTheme.labelSmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    Widget dot(GuideTab tab, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: starMapColor(tab, cs),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: style),
      ],
    );
    Widget line(String label, _Stroke stroke) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: const Size(16, 3),
          painter: _LegendLine(
            color: switch (stroke) {
              _Stroke.dashed => cs.onSurfaceVariant,
              _Stroke.faint => cs.onSurface.withValues(alpha: 0.3),
              _Stroke.solid => cs.onSurface.withValues(alpha: 0.55),
            },
            stroke: stroke,
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: style),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        children: [
          dot(GuideTab.people, _kPeople),
          dot(GuideTab.places, _kPlaces),
          dot(GuideTab.terms, _kTerms),
          line(_kTie, _Stroke.solid),
          line(_kThrough, _Stroke.faint),
          // A guide without Book Knowledge links has none to show.
          if (_map.links.isNotEmpty) line(_kTogether, _Stroke.dashed),
        ],
      ),
    );
  }

  /// Below the map, as long as it needs: the page scrolls to show it all.
  Widget _card(ThemeData theme) {
    final cs = theme.colorScheme;
    final tt = theme.textTheme;
    final star = _selected == null ? null : _map.byKey[_selected];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: star == null
          ? Text(
              _kHelp,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            )
          : _details(theme, star),
    );
  }

  Widget _details(ThemeData theme, MapStar star) {
    final cs = theme.colorScheme;
    final tt = theme.textTheme;
    final key = star.entity.key;
    final ties = _map.ties.where((e) => edgeTouches(e, key)).length;
    final together = _map.links.where((e) => edgeTouches(e, key)).length;
    final about = switch (widget.chronicle[key]?.about) {
      final text? => tidyLine(text),
      null => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                star.entity.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              '${_kindLabel(star.entity.tab)} · $ties '
              '${ties == 1 ? _kTieCount : _kTiesCount}'
              '${together == 0 ? '' : ' · $together $_kTogetherCount'}',
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
        if (about != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: ConstellationsLinkedText(
              text: about,
              view: widget.view,
              selfKey: key,
              style: tt.bodyMedium,
              onOpenEntity: widget.onOpenEntity,
            ),
          ),
        Row(
          children: [
            OutlinedButton(
              style: _compact,
              onPressed: () => widget.onOpenEntity(key),
              child: const Text(_kOpen),
            ),
            const SizedBox(width: 8),
            if (ties > 0)
              OutlinedButton(
                style: _compact,
                onPressed: () => widget.onShowTies(key),
                child: const Text(_kShowTies),
              ),
            const Spacer(),
            TextButton(
              style: _compact,
              onPressed: () => _select(null),
              child: const Text(_kClear),
            ),
          ],
        ),
      ],
    );
  }

  static final _compact = ButtonStyle(
    visualDensity: VisualDensity.compact,
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  );
}

class _StarMapPainter extends CustomPainter {
  _StarMapPainter({
    required this.map,
    required this.zoom,
    required Animation<double> motion,
    required this.where,
    required this.selected,
    required this.near,
    required this.second,
    required this.label,
    required this.cs,
  }) : far = {for (final e in second) e.b.entity.key},
       super(repaint: Listenable.merge([zoom, motion]));

  final StarMap map;
  final TransformationController zoom;
  final MapPoint Function(MapStar star) where;
  final String? selected;
  final Set<String> near;

  /// Ties one step past the picked star's, drawn thin, out to [far].
  final List<MapEdge> second;
  final Set<String> far;
  final TextPainter Function(MapStar star) label;
  final ColorScheme cs;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = zoom.value.getMaxScaleOnAxis();
    // Stars grow a little as you zoom; lines and names keep their size.
    final grow = math.sqrt(scale);
    Offset at(MapStar s) {
      final p = where(s);
      return Offset(p.x * size.width, p.y * size.height);
    }

    final thin = (size.width / _kBookOrbitWidth).clamp(0.5, 1.0) / scale;
    final picked = selected;
    bool lit(MapEdge e) => picked == null || edgeTouches(e, picked);

    final dash = Paint()..style = PaintingStyle.stroke;
    for (final edge in map.links) {
      dash
        ..color = cs.onSurfaceVariant.withValues(alpha: lit(edge) ? 0.45 : 0.07)
        ..strokeWidth = math.max(
          1 / scale,
          math.min(2, 0.6 + edge.weight * 1.4) * thin,
        );
      _dashed(canvas, at(edge.a), at(edge.b), dash, 4 / scale, 5 / scale);
    }
    final line = Paint()..strokeCap = StrokeCap.round;
    for (final edge in map.ties) {
      line
        ..color = cs.onSurface.withValues(alpha: lit(edge) ? 0.55 : 0.08)
        ..strokeWidth =
            math.min(5.5, 1.2 + math.log(edge.weight + 1) / math.ln2 * 1.1) *
            thin;
      canvas.drawLine(at(edge.a), at(edge.b), line);
    }
    // Dashes already mean often together, as on BookOrbit's map, so a tie
    // one step further is a thinner, fainter solid line.
    final faint = Paint()
      ..strokeCap = StrokeCap.round
      ..color = cs.onSurface.withValues(alpha: 0.3)
      ..strokeWidth = 1.2 * thin;
    for (final edge in second) {
      canvas.drawLine(at(edge.a), at(edge.b), faint);
    }

    final fill = Paint();
    for (final star in map.stars) {
      final key = star.entity.key;
      final isFar = far.contains(key);
      final dim = selected != null && !near.contains(key) && !isFar;
      final color = starMapColor(star.entity.tab, cs);
      final r = star.radius * grow / scale;
      fill.color = color.withValues(
        alpha: dim
            ? 0.04
            : isFar
            ? 0.1
            : 0.15,
      );
      canvas.drawCircle(at(star), r * 2.4, fill);
      fill.color = color.withValues(
        alpha: dim
            ? 0.25
            : isFar
            ? 0.7
            : 1,
      );
      canvas.drawCircle(at(star), r, fill);
      if (star.entity.key == selected) {
        canvas.drawCircle(
          at(star),
          r + 1.5 / scale,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 / scale
            ..color = cs.onSurface,
        );
      }
    }

    // Names in rank order, the picked star's web first; a name that would
    // overlap one already drawn is left out, so the map stays readable.
    final placed = <Rect>[];
    final order = [
      for (final star in map.stars)
        if (near.contains(star.entity.key)) star,
      for (final star in map.stars)
        if (far.contains(star.entity.key)) star,
      for (final star in map.stars)
        if (!near.contains(star.entity.key) && !far.contains(star.entity.key))
          star,
    ];
    for (final star in order) {
      final isNear = near.contains(star.entity.key);
      final text = label(star);
      final w = text.width / scale;
      final h = text.height / scale;
      final p = at(star);
      final gap = (star.radius * grow + 5) / scale;
      final right = where(star).x <= 0.75;
      final rect = Rect.fromLTWH(
        right ? p.dx + gap : p.dx - gap - w,
        p.dy - h / 2,
        w,
        h,
      );
      if (placed.any((r) => r.overlaps(rect))) continue;
      placed.add(rect);
      final isFar = far.contains(star.entity.key);
      final dim = selected != null && !isNear;
      canvas.save();
      canvas.translate(rect.left, rect.top);
      canvas.scale(1 / scale);
      if (dim) {
        canvas.saveLayer(
          Offset.zero & text.size,
          Paint()..color = Color(isFar ? 0x99000000 : 0x40000000),
        );
      }
      text.paint(canvas, Offset.zero);
      if (dim) canvas.restore();
      canvas.restore();
    }
  }

  static void _dashed(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint paint,
    double on,
    double off,
  ) {
    final total = (b - a).distance;
    if (total == 0) return;
    final dir = (b - a) / total;
    for (var d = 0.0; d < total; d += on + off) {
      canvas.drawLine(a + dir * d, a + dir * math.min(d + on, total), paint);
    }
  }

  @override
  bool shouldRepaint(_StarMapPainter old) =>
      old.map != map ||
      old.selected != selected ||
      old.near != near ||
      old.second != second ||
      old.cs != cs;
}

enum _Stroke { solid, faint, dashed }

class _LegendLine extends CustomPainter {
  _LegendLine({required this.color, required this.stroke});

  final Color color;
  final _Stroke stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = stroke == _Stroke.solid ? 2 : 1;
    final y = size.height / 2;
    switch (stroke) {
      case _Stroke.solid || _Stroke.faint:
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      case _Stroke.dashed:
        for (var x = 0.0; x < size.width; x += 6) {
          canvas.drawLine(
            Offset(x, y),
            Offset(math.min(x + 3, size.width), y),
            paint,
          );
        }
    }
  }

  @override
  bool shouldRepaint(_LegendLine old) =>
      old.color != color || old.stroke != stroke;
}
