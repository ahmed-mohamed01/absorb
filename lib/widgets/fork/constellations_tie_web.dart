import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/guide_chapters.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import '../../services/fork/story_guide_tie_types.dart';
import '../../services/fork/tie_web.dart';
import 'constellations_star_map.dart';
import 'constellations_ties.dart';

const _kNoTies = 'No ties yet up to this point.';
const _kAll = 'All';
const _kOne = 'One';
const _kWebHeight = 300.0;

// The widest the centre's name box grows before it wraps.
const _kCentreMax = 170.0;

// Room left beside the circle for a name.
const _kLabelWidth = 84.0;

/// One hue per tie group, turned around the colour wheel from the primary
/// colour, so a family line never reads as a rival's.
Map<String, Color> constellationsTieColors(ColorScheme scheme) {
  final groups = [for (final g in kGuideTieGroups) g.group, kTieOtherGroup];
  final base = HSLColor.fromColor(scheme.primary);
  final dark = scheme.brightness == Brightness.dark;
  return {
    for (var i = 0; i < groups.length; i++)
      groups[i]: base
          .withHue((base.hue + i * 360 / groups.length) % 360)
          .withSaturation(math.max(base.saturation, 0.45))
          .withLightness(dark ? 0.68 : 0.42)
          .toColor(),
  };
}

/// A name picked outside the Ties tab, to show on it.
typedef TiesFocus = ({String key, DateTime at});

/// The Ties tab: All, the whole map so far, or One, a single person and
/// their ties. All comes first; Show ties on a star opens One on it.
class ConstellationsTiesTab extends StatefulWidget {
  const ConstellationsTiesTab({
    super.key,
    required this.guide,
    required this.view,
    required this.centres,
    required this.chronicle,
    required this.units,
    required this.onAskJump,
    required this.onOpenEntity,
    this.focus,
    this.controller,
  });

  final StoryGuide guide;
  final GuideView view;
  final List<GuideEntityView> centres;
  final Map<String, ChronicleView> chronicle;
  final List<GuideUnit> units;
  final void Function(GuideAnchor at) onAskJump;
  final void Function(String entityKey) onOpenEntity;

  /// On All the name is picked on the map, or One opens on it when the map
  /// leaves it out; on One it becomes the centre.
  final ValueListenable<TiesFocus?>? focus;
  final ScrollController? controller;

  @override
  State<ConstellationsTiesTab> createState() => _ConstellationsTiesTabState();
}

class _ConstellationsTiesTabState extends State<ConstellationsTiesTab> {
  bool _all = true;
  String? _centre;
  final _map = GlobalKey<ConstellationsStarMapState>();

  @override
  void initState() {
    super.initState();
    widget.focus?.addListener(_focused);
  }

  @override
  void didUpdateWidget(ConstellationsTiesTab old) {
    super.didUpdateWidget(old);
    if (old.focus != widget.focus) {
      old.focus?.removeListener(_focused);
      widget.focus?.addListener(_focused);
    }
  }

  @override
  void dispose() {
    widget.focus?.removeListener(_focused);
    super.dispose();
  }

  void _focused() {
    final key = widget.focus?.value?.key;
    if (key == null) return;
    if (_all && (_map.currentState?.pick(key) ?? false)) return;
    _showTies(key);
  }

  void _showTies(String key) => setState(() {
    _all = false;
    _centre = key;
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            style: ButtonStyle(
              visualDensity: VisualDensity.compact,
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            segments: const [
              ButtonSegment(value: true, label: Text(_kAll)),
              ButtonSegment(value: false, label: Text(_kOne)),
            ],
            selected: {_all},
            onSelectionChanged: (v) => setState(() => _all = v.first),
          ),
        ),
        Expanded(
          child: _all
              ? ConstellationsStarMap(
                  key: _map,
                  view: widget.view,
                  chronicle: widget.chronicle,
                  onOpenEntity: widget.onOpenEntity,
                  onShowTies: _showTies,
                  controller: widget.controller,
                )
              : ConstellationsTieWeb(
                  guide: widget.guide,
                  view: widget.view,
                  centres: widget.centres,
                  centreKey: _centre,
                  chronicle: widget.chronicle,
                  units: widget.units,
                  onAskJump: widget.onAskJump,
                  onOpenEntity: widget.onOpenEntity,
                  controller: widget.controller,
                ),
        ),
      ],
    );
  }
}

/// One person in the middle and who they are tied to so far around them,
/// names outside the circle. A name recentres the web; the centre's name
/// opens their page. Below it, the ties in words with their quotes.
class ConstellationsTieWeb extends StatefulWidget {
  const ConstellationsTieWeb({
    super.key,
    required this.guide,
    required this.view,
    required this.centres,
    required this.chronicle,
    required this.units,
    required this.onAskJump,
    required this.onOpenEntity,
    this.centreKey,
    this.controller,
  });

  final StoryGuide guide;
  final GuideView view;

  /// The picker's people; the first is the default centre.
  final List<GuideEntityView> centres;

  /// A centre picked elsewhere (Show ties on the All map).
  final String? centreKey;
  final Map<String, ChronicleView> chronicle;
  final List<GuideUnit> units;
  final void Function(GuideAnchor at) onAskJump;
  final void Function(String entityKey) onOpenEntity;
  final ScrollController? controller;

  @override
  State<ConstellationsTieWeb> createState() => _ConstellationsTieWebState();
}

class _ConstellationsTieWebState extends State<ConstellationsTieWeb> {
  late String? _picked = widget.centreKey;
  List<TieNeighbour> _rows = const [];

  @override
  void initState() {
    super.initState();
    _rows = _neighbours();
  }

  @override
  void didUpdateWidget(ConstellationsTieWeb old) {
    super.didUpdateWidget(old);
    if (old.centreKey != widget.centreKey && widget.centreKey != null) {
      _picked = widget.centreKey;
      _rows = _neighbours();
    }
    if (old.view != widget.view || old.centres != widget.centres) {
      // A pick that the new cut no longer shows falls back to the default.
      if (_picked != null && widget.view.byKey[_picked] == null) {
        _picked = null;
      }
      _rows = _neighbours();
    }
  }

  GuideEntityView? get _centre {
    final picked = _picked;
    if (picked != null) return widget.view.byKey[picked];
    return widget.centres.isEmpty ? null : widget.centres.first;
  }

  List<TieNeighbour> _neighbours() {
    final centre = _centre;
    return centre == null ? const [] : tieNeighbours(widget.view, centre.key);
  }

  void _recentre(String key) => setState(() {
    _picked = key;
    _rows = _neighbours();
  });

  @override
  Widget build(BuildContext context) {
    final centre = _centre;
    final theme = Theme.of(context);
    if (centre == null) {
      return Center(
        child: Text(
          _kNoTies,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return CustomScrollView(
      controller: widget.controller,
      slivers: [
        SliverToBoxAdapter(child: _picker(context, centre)),
        SliverToBoxAdapter(
          child: SizedBox(
            height: _kWebHeight,
            child: _TieWebDiagram(
              centre: centre,
              rows: _rows,
              colors: constellationsTieColors(theme.colorScheme),
              onRecentre: _recentre,
              onOpenCentre: () => widget.onOpenEntity(centre.key),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          sliver: ConstellationsTies(
            guide: widget.guide,
            view: widget.view,
            entity: centre,
            pairText: widget.chronicle[centre.key]?.pairText ?? const {},
            units: widget.units,
            onAskJump: widget.onAskJump,
            onOpenEntity: _recentre,
          ),
        ),
      ],
    );
  }

  Widget _picker(BuildContext context, GuideEntityView centre) {
    final people = [
      ...widget.centres,
      if (!widget.centres.any((e) => e.key == centre.key)) centre,
    ];
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        itemCount: people.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final person = people[i];
          return ChoiceChip(
            label: Text(person.label),
            selected: person.key == centre.key,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => _recentre(person.key),
          );
        },
      ),
    );
  }
}

class _TieWebDiagram extends StatelessWidget {
  const _TieWebDiagram({
    required this.centre,
    required this.rows,
    required this.colors,
    required this.onRecentre,
    required this.onOpenCentre,
  });

  final GuideEntityView centre;
  final List<TieNeighbour> rows;
  final Map<String, Color> colors;
  final void Function(String key) onRecentre;
  final VoidCallback onOpenCentre;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tt = theme.textTheme;
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        final mid = size.center(Offset.zero);
        final radius = math.max(
          40.0,
          math.min(size.width / 2 - _kLabelWidth - 8, size.height / 2 - 24),
        );
        final points = [
          for (var i = 0; i < rows.length; i++)
            mid +
                Offset.fromDirection(
                  -math.pi / 2 + i * 2 * math.pi / rows.length,
                  radius,
                ),
        ];
        return Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _TieLinesPainter(
                  mid: mid,
                  points: points,
                  colors: [
                    for (final row in rows)
                      colors[row.group] ?? colors[kTieOtherGroup]!,
                  ],
                  widths: [for (final row in rows) _width(row.count)],
                ),
              ),
            ),
            for (var i = 0; i < rows.length; i++)
              _label(context, rows[i], points[i], mid, tt, cs),
            // Sized to the name, so a short one never wraps mid-word.
            Positioned(
              left: mid.dx - _kCentreMax / 2,
              top: mid.dy - 30,
              width: _kCentreMax,
              height: 60,
              child: Center(
                child: Semantics(
                  button: true,
                  label: centre.label,
                  excludeSemantics: true,
                  child: Material(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: onOpenCentre,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text(
                          centre.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: tt.labelLarge?.copyWith(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static double _width(int count) => (1.0 + count / 3).clamp(1.0, 4.0);

  /// A name just outside its point on the circle, set toward the side it
  /// sits on so it never runs over the lines.
  Widget _label(
    BuildContext context,
    TieNeighbour row,
    Offset at,
    Offset mid,
    TextTheme tt,
    ColorScheme cs,
  ) {
    final dir = at - mid;
    final unit = dir.distance == 0 ? Offset.zero : dir / dir.distance;
    final anchor = at + unit * 10;
    final right = unit.dx > 0.3;
    final left = unit.dx < -0.3;
    final top = unit.dy < 0;
    final x = right
        ? anchor.dx
        : left
        ? anchor.dx - _kLabelWidth
        : anchor.dx - _kLabelWidth / 2;
    final y = left || right
        ? anchor.dy - 11
        : (top ? anchor.dy - 22 : anchor.dy);
    final color = colors[row.group] ?? colors[kTieOtherGroup]!;
    return Positioned(
      left: x,
      top: y,
      width: _kLabelWidth,
      height: 22,
      child: Semantics(
        button: true,
        label: '${row.other.label}, ${tieGroupLabel(row.group)}',
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onRecentre(row.other.key),
          child: Align(
            alignment: right
                ? Alignment.centerLeft
                : left
                ? Alignment.centerRight
                : Alignment.center,
            child: Text(
              row.other.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.labelMedium?.copyWith(
                color: cs.onSurface,
                decoration: TextDecoration.underline,
                decorationColor: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TieLinesPainter extends CustomPainter {
  _TieLinesPainter({
    required this.mid,
    required this.points,
    required this.colors,
    required this.widths,
  });

  final Offset mid;
  final List<Offset> points;
  final List<Color> colors;
  final List<double> widths;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < points.length; i++) {
      final paint = Paint()
        ..color = colors[i]
        ..strokeWidth = widths[i]
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(mid, points[i], paint);
      canvas.drawCircle(points[i], 4, Paint()..color = colors[i]);
    }
  }

  @override
  bool shouldRepaint(_TieLinesPainter old) =>
      old.mid != mid ||
      !_same(old.points, points) ||
      !_same(old.colors, colors) ||
      !_same(old.widths, widths);

  static bool _same<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
