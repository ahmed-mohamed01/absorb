import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/fork/sky_layout.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import '../../services/fork/story_guide_tie_types.dart';

const String _kUpToThisPage = 'Up to this page';
const String _kNoTies = 'No ties yet up to this point.';
const String _kBack = 'Back';
const String _kCapped =
    'Showing the $kSkyMaxNodes most connected. '
    'The rest are in the lists.';
const int _kAlwaysLabelled = 30;
const int _kCacheSize = 24;

class ConstellationsSky extends StatefulWidget {
  const ConstellationsSky({
    super.key,
    required this.guide,
    required this.cut,
    required this.onOpenEntity,
    this.loadLayout = _loadLayout,
  });

  final StoryGuide guide;
  final ReaderCut cut;
  final void Function(String entityKey) onOpenEntity;
  final Future<SkyFrame> Function(StoryGuide, ReaderCut) loadLayout;

  @override
  State<ConstellationsSky> createState() => _ConstellationsSkyState();
}

Future<SkyFrame> _loadLayout(StoryGuide guide, ReaderCut cut) =>
    compute(layoutSkyFrame, (guide, cut));

class _ConstellationsSkyState extends State<ConstellationsSky> {
  final _frames = <String, SkyFrame>{};
  final _hidden = <String>{};
  final _transform = TransformationController();
  late List<SkyStop> _stops;
  late int _stop;
  SkyFrame? _shown;
  bool _zoomed = false;
  bool _loading = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _stops = skyStops(widget.guide, widget.cut);
    _stop = _stops.length - 1;
    _transform.addListener(_onTransform);
    _load();
  }

  @override
  void didUpdateWidget(ConstellationsSky old) {
    super.didUpdateWidget(old);
    if (!identical(old.guide, widget.guide)) {
      _generation++;
      _frames.clear();
      _shown = null;
    }
    if (old.guide == widget.guide && old.cut == widget.cut) return;
    final atLive = _stop == _stops.length - 1;
    _stops = skyStops(widget.guide, widget.cut);
    _stop = atLive ? _stops.length - 1 : math.min(_stop, _stops.length - 1);
    _load();
  }

  @override
  void dispose() {
    _transform
      ..removeListener(_onTransform)
      ..dispose();
    super.dispose();
  }

  void _onTransform() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.6;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  String _cacheKey(int stop) {
    final cut = _stops[stop].cut;
    final placed = cut.placedQuotes.toList()..sort();
    return '${cut.s}:${cut.o}:${cut.matches}:${placed.join('\u0000')}';
  }

  void _load() {
    if (_loading) return;
    _loading = true;
    scheduleMicrotask(() => unawaited(_loadLatest()));
  }

  Future<void> _loadLatest() async {
    if (!mounted) return;
    final generation = _generation;
    final cut = _stops[_stop].cut;
    final key = _cacheKey(_stop);
    try {
      final cached = _frames.remove(key);
      final frame = cached ?? await widget.loadLayout(widget.guide, cut);
      if (!mounted || generation != _generation) return;
      _frames[key] = frame;
      if (_frames.length > _kCacheSize) _frames.remove(_frames.keys.first);
      if (_cacheKey(_stop) == key) setState(() => _shown = frame);
    } finally {
      _loading = false;
      if (mounted && (generation != _generation || _cacheKey(_stop) != key)) {
        _load();
      }
    }
  }

  void _onSlide(double value) {
    final stop = value.round();
    if (stop == _stop) return;
    setState(() => _stop = stop);
    _load();
  }

  void _toggleGroup(String group) {
    setState(() {
      if (!_hidden.remove(group)) _hidden.add(group);
    });
  }

  void _back() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final frame = _shown;
    final groups = frame == null ? const <String>[] : _groupsIn(frame.layout);
    final colors = _groupColors(scheme);
    return ColoredBox(
      color: _skyColor(scheme),
      child: Stack(
        children: [
          Positioned.fill(
            child: frame == null
                ? const Center(child: CircularProgressIndicator())
                : _sky(frame, colors, scheme),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(
                  children: [
                    IconButton.filledTonal(
                      tooltip: _kBack,
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: _back,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: _legend(groups, colors, scheme)),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 0,
            child: SafeArea(top: false, child: _card(frame, scheme)),
          ),
        ],
      ),
    );
  }

  Widget _legend(
    List<String> groups,
    Map<String, Color> colors,
    ColorScheme scheme,
  ) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final group in groups)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                selected: !_hidden.contains(group),
                avatar: CircleAvatar(
                  radius: 5,
                  backgroundColor: _hidden.contains(group)
                      ? scheme.outline
                      : colors[group],
                ),
                label: Text(_groupLabel(group)),
                onSelected: (_) => _toggleGroup(group),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card(SkyFrame? frame, ColorScheme scheme) {
    final theme = Theme.of(context);
    final last = _stops.length - 1;
    return Card(
      color: scheme.surfaceContainerHigh,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(_kUpToThisPage, style: theme.textTheme.titleSmall),
                const Spacer(),
                Flexible(
                  child: Text(
                    _stops[_stop].label,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            if (last > 0)
              Slider(
                min: 0,
                max: last.toDouble(),
                divisions: last,
                value: _stop.toDouble(),
                onChanged: _onSlide,
              )
            else
              const SizedBox(height: 8),
            if (frame != null && frame.layout.dropped > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  _kCapped,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sky(SkyFrame frame, Map<String, Color> colors, ColorScheme scheme) {
    final layout = frame.layout;
    final edges = [
      for (final edge in layout.edges)
        if (!_hidden.contains(edge.group)) edge,
    ];
    final weights = <String, int>{};
    for (final edge in edges) {
      weights[edge.a] = (weights[edge.a] ?? 0) + 1;
      weights[edge.b] = (weights[edge.b] ?? 0) + 1;
    }
    if (weights.isEmpty) {
      return Center(
        child: Text(
          _kNoTies,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
      );
    }
    final ranked = weights.keys.toList()
      ..sort((x, y) => weights[y]!.compareTo(weights[x]!));
    final labelled = ranked.take(_kAlwaysLabelled).toSet();
    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = MediaQuery.paddingOf(context);
        final area = Rect.fromLTRB(
          60,
          padding.top + 88,
          constraints.maxWidth - 60,
          constraints.maxHeight - padding.bottom - 170,
        );
        Offset place(String key) {
          final p = layout.positions[key]!;
          return Offset(
            area.left + p.x * math.max(area.width, 0),
            area.top + p.y * math.max(area.height, 0),
          );
        }

        return InteractiveViewer(
          transformationController: _transform,
          minScale: 0.6,
          maxScale: 5,
          boundaryMargin: const EdgeInsets.all(240),
          child: SizedBox(
            width: constraints.maxWidth,
            height: constraints.maxHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _SkyPainter(
                      lines: [
                        for (final edge in edges)
                          (place(edge.a), place(edge.b), colors[edge.group]!),
                      ],
                      dust: scheme.onSurface,
                    ),
                  ),
                ),
                for (final key in ranked)
                  _star(
                    key: key,
                    name: frame.names[key] ?? '',
                    weight: weights[key]!,
                    at: place(key),
                    labelled: _zoomed || labelled.contains(key),
                    scheme: scheme,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _star({
    required String key,
    required String name,
    required int weight,
    required Offset at,
    required bool labelled,
    required ColorScheme scheme,
  }) {
    const width = 120.0;
    final radius = math.min(3 + 2.2 * math.sqrt(weight), 13).toDouble();
    return Positioned(
      left: at.dx - width / 2,
      top: at.dy - radius - 6,
      width: width,
      child: Semantics(
        button: true,
        label: name,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onOpenEntity(key),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(6),
                child: Container(
                  width: radius * 2,
                  height: radius * 2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: scheme.primary,
                    boxShadow: [
                      BoxShadow(
                        color: scheme.primary.withValues(alpha: 0.55),
                        blurRadius: radius * 1.6,
                        spreadRadius: radius * 0.3,
                      ),
                    ],
                  ),
                ),
              ),
              if (labelled)
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurface.withValues(alpha: 0.85),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

List<String> _groupsIn(SkyLayout layout) {
  final present = {for (final edge in layout.edges) edge.group};
  return [
    for (final group in kGuideTieGroups)
      if (present.contains(group.group)) group.group,
    if (present.contains(kSkyOtherGroup)) kSkyOtherGroup,
  ];
}

String _groupLabel(String group) {
  for (final known in kGuideTieGroups) {
    if (known.group == group) return known.label;
  }
  return kSkyOtherLabel;
}

Color _skyColor(ColorScheme scheme) {
  final dark = scheme.brightness == Brightness.dark;
  return Color.alphaBlend(
    scheme.primary.withValues(alpha: dark ? 0.07 : 0.05),
    dark ? scheme.surfaceContainerLowest : scheme.surfaceContainerHigh,
  );
}

/// One hue per group, turned around the colour wheel from the primary colour.
Map<String, Color> _groupColors(ColorScheme scheme) {
  final groups = [for (final g in kGuideTieGroups) g.group, kSkyOtherGroup];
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

class _SkyPainter extends CustomPainter {
  _SkyPainter({required this.lines, required this.dust});

  final List<(Offset, Offset, Color)> lines;
  final Color dust;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(1);
    final dot = Paint()..color = dust.withValues(alpha: 0.12);
    for (var i = 0; i < 70; i++) {
      canvas.drawCircle(
        Offset(
          random.nextDouble() * size.width,
          random.nextDouble() * size.height,
        ),
        random.nextDouble() * 1.2 + 0.3,
        dot,
      );
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (final (a, b, color) in lines) {
      canvas.drawLine(a, b, stroke..color = color.withValues(alpha: 0.7));
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) =>
      old.dust != dust || !listEquals(old.lines, lines);
}
