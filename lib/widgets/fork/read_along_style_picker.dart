// Fork-owned: read-along settings and the illustrated highlight previews.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../services/fork/bt_route_offset.dart';
import '../../services/fork/narration_words.dart';
import '../../services/lyrics_service.dart';
import '../../services/player_settings.dart';

class ForkReadAlongSettings extends StatelessWidget {
  const ForkReadAlongSettings({
    super.key,
    required this.narrated,
    required this.eink,
    required this.colors,
    required this.page,
    required this.ink,
    required this.accent,
    required this.section,
    required this.onChanged,
  });

  final bool narrated, eink;
  final ColorScheme colors;
  final Color page, ink, accent;
  final Widget Function(String) section;
  final VoidCallback onChanged;

  Future<void> _follow(String mode) async {
    LyricsService.instance.readAlongMode = mode;
    onChanged();
    await PlayerSettings.setReadAlongMode(mode);
    await LyricsService.instance.reloadDisplayPrefs();
  }

  @override
  Widget build(BuildContext context) {
    if (eink) return const SizedBox.shrink();
    final locked = narrated && ForkReadAlongStyle.current == 'lamp';
    final mode = locked ? 'word' : LyricsService.instance.readAlongMode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (narrated) ...[
          section('Read along style'),
          ForkReadAlongStylePicker(
            colors: colors,
            page: page,
            ink: ink,
            accent: accent,
            onChanged: onChanged,
          ),
        ],
        section('Read along mode'),
        ForkCardChoices<String>(
          colors: colors,
          columns: 5,
          selected: mode,
          disabled: locked ? const {'sentence'} : const {},
          onSelected: _follow,
          cards: [
            for (final byWord in [false, true])
              ForkCard(
                value: byWord ? 'word' : 'sentence',
                title: byWord ? 'Word' : 'Sentence',
                hint: byWord
                    ? 'Follows the narration word by word'
                    : 'Follows the narration sentence by sentence',
                painter: _TilePainter(
                  style: 'mode',
                  byWord: byWord,
                  page: page,
                  ink: ink,
                  accent: accent,
                ),
              ),
          ],
        ),
        _Caption(locked ? 'Lamplight always follows words' : ' ', colors),
        if (ForkBtRouteOffset.supported)
          _BluetoothDelaySwitch(colors: colors, onChanged: onChanged),
      ],
    );
  }
}

/// Whether the sync offset is set from the earbuds in use.
class _BluetoothDelaySwitch extends StatelessWidget {
  const _BluetoothDelaySwitch({required this.colors, required this.onChanged});

  final ColorScheme colors;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('Match Bluetooth delay', style: tt.bodyMedium),
      subtitle: Text(
        'Sets the sync offset for each pair of earbuds from the delay the '
        'phone reports. Sync buttons fine-tune it, remembered per pair.',
        style: tt.bodySmall?.copyWith(color: colors.onSurfaceVariant),
      ),
      value: ForkBtRouteOffset.autoNow,
      onChanged: (value) async {
        // Redraw before awaiting: the sheet may be gone once the write ends.
        final saving = ForkBtRouteOffset.setAuto(value);
        onChanged();
        await saving;
        await LyricsService.instance.refreshRoute();
      },
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.label, this.colors);

  final String label;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) => Text(
    label,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
  );
}

/// One illustrated choice in a [ForkCardChoices] row.
class ForkCard<T> {
  const ForkCard({
    required this.value,
    required this.title,
    required this.hint,
    required this.painter,
  });

  final T value;
  final String title, hint;
  final CustomPainter painter;
}

/// A row of small illustrated cards with the colour swatches' ring and frame,
/// sharing the row equally, or each one of [columns] equal slots so a short
/// row matches the size of a full one above it.
class ForkCardChoices<T> extends StatelessWidget {
  const ForkCardChoices({
    super.key,
    required this.colors,
    required this.cards,
    required this.selected,
    required this.onSelected,
    this.disabled = const {},
    this.columns,
  });

  final ColorScheme colors;
  final List<ForkCard<T>> cards;
  final T selected;
  final ValueChanged<T> onSelected;
  final Set<T> disabled;
  final int? columns;

  @override
  Widget build(BuildContext context) {
    Widget card(ForkCard<T> c) => _ForkCardTile(
      card: c,
      colors: colors,
      selected: c.value == selected,
      onTap: disabled.contains(c.value) ? null : () => onSelected(c.value),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, c) in cards.indexed) ...[
          if (index > 0) const SizedBox(width: 6),
          Expanded(child: card(c)),
        ],
        for (var i = cards.length; i < (columns ?? 0); i++) ...[
          const SizedBox(width: 6),
          const Expanded(child: SizedBox.shrink()),
        ],
      ],
    );
  }
}

class _ForkCardTile<T> extends StatelessWidget {
  const _ForkCardTile({
    required this.card,
    required this.colors,
    required this.selected,
    required this.onTap,
  });

  final ForkCard<T> card;
  final ColorScheme colors;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = colors;
    final tt = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: '${card.title}. ${card.hint}',
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: card.hint,
        excludeFromSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Opacity(
            opacity: onTap == null ? .45 : 1,
            child: Column(
              children: [
                // The same ring and inner frame as the colour swatches.
                Container(
                  height: 52,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? cs.primary : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: cs.onSurface.withValues(alpha: 0.22),
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: card.painter,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  card.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: tt.labelSmall?.copyWith(
                    color: selected ? cs.onSurface : cs.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ForkReadAlongStylePicker extends StatefulWidget {
  const ForkReadAlongStylePicker({
    super.key,
    required this.colors,
    required this.page,
    required this.ink,
    required this.accent,
    required this.onChanged,
  });

  final ColorScheme colors;
  final Color page, ink, accent;
  final VoidCallback onChanged;

  @override
  State<ForkReadAlongStylePicker> createState() =>
      _ForkReadAlongStylePickerState();
}

class _ForkReadAlongStylePickerState extends State<ForkReadAlongStylePicker> {
  static const _tiles = [
    ('classic', 'Classic', 'Colors the sentence'),
    ('glide', 'Glide', 'Slides word to word'),
    ('marker', 'Highlighter', 'Strokes each line'),
    ('lamp', 'Lamplight', 'Lights the word, dims the rest'),
    ('ink', 'Ink trail', "Inks words as they're read"),
  ];
  static const _tips = [
    ('marker', 'Marker', 'Strokes each line'),
    ('pen', 'Underline', 'Underlines as it reads'),
  ];

  Future<void> _pick(String style) async {
    setState(() => ForkReadAlongStyle.current = style);
    widget.onChanged();
    await ForkReadAlongStyle.set(style);
  }

  _TilePainter _painter(String style, bool byWord) => _TilePainter(
    style: style,
    byWord: byWord,
    page: widget.page,
    ink: widget.ink,
    accent: widget.accent,
  );

  @override
  Widget build(BuildContext context) {
    final style = ForkReadAlongStyle.current;
    final highlighter = style == 'marker' || style == 'pen';
    final byWord = LyricsService.instance.readAlongMode == 'word';
    // Highlighter stands for both of its tips in the row.
    final shown = highlighter ? 'marker' : style;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ForkCardChoices<String>(
          colors: widget.colors,
          selected: shown,
          onSelected: (id) => _pick(id == 'marker' && highlighter ? style : id),
          cards: [
            for (final (id, title, hint) in _tiles)
              ForkCard(
                value: id,
                title: title,
                hint: hint,
                painter: _painter(
                  id == 'marker' && highlighter ? style : id,
                  ForkReadAlongStyle.followsWords(id, byWord),
                ),
              ),
          ],
        ),
        if (highlighter) ...[
          const SizedBox(height: 8),
          ForkCardChoices<String>(
            colors: widget.colors,
            columns: 5,
            selected: style,
            onSelected: _pick,
            cards: [
              for (final (id, title, hint) in _tips)
                ForkCard(
                  value: id,
                  title: title,
                  hint: hint,
                  painter: _painter(id, byWord),
                ),
            ],
          ),
        ],
        const SizedBox(height: 4),
        _Caption(
          [..._tiles, ..._tips].firstWhere((tile) => tile.$1 == style).$3,
          widget.colors,
        ),
      ],
    );
  }
}

/// Three lines of text as bars, the middle one being read, marked the way
/// [style] marks it.
class _TilePainter extends CustomPainter {
  _TilePainter({
    required this.style,
    required this.byWord,
    required this.page,
    required this.ink,
    required this.accent,
  });

  final String style;
  final bool byWord;
  final Color page, ink, accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = page);
    final x = size.width * .14;
    final w = size.width - 2 * x;
    final y = size.height * .5;
    final darkInk = ink.computeLuminance() < .5;
    final blend = darkInk ? BlendMode.multiply : BlendMode.screen;
    final rest = ink.withValues(
      alpha: style == 'lamp' ? forkReadAlongDimOpacity : .34,
    );
    final lit = ink.withValues(alpha: .82);
    Rect line(double from, double to, double yy) =>
        Rect.fromLTRB(x + from, yy - 1.5, x + to, yy + 1.5);
    void bar(Rect r, Color color) =>
        _rounded(canvas, r, 1.5, Paint()..color = color);
    Paint shape(double alpha) => Paint()
      ..color = accent.withValues(alpha: alpha)
      ..blendMode = blend;

    final word = line(w * .42, w * .64, y);
    final middle = line(0, w, y);
    final band = Rect.fromCenter(center: middle.center, width: w, height: 7);
    final heard = byWord ? band.left + w * .62 : band.right;
    bar(line(0, w * .9, size.height * .26), rest);
    bar(line(0, w * .6, size.height * .74), rest);
    if (style == 'mode') {
      bar(middle, rest);
      bar(byWord ? word : middle, accent);
      return;
    }
    switch (style) {
      case 'glide':
        _rounded(canvas, _pad(band, 3, 1), 6, shape(_glideBand));
      case 'marker':
        _drawMarkerStroke(
          canvas,
          _pad(Rect.fromLTRB(band.left, band.top, heard, band.bottom), 2, 1),
          8,
          shape(_markerAlpha),
        );
      case 'lamp':
        _rounded(canvas, _pad(band, 4, 1), 6, shape(_lampBandAlpha));
        _lampLight(canvas, _lampBounds(_pad(word, 0, 2)), accent, blend: blend);
      case 'pen':
        _rounded(
          canvas,
          Rect.fromLTRB(x, y + 3.5, heard, y + 5.5),
          2,
          Paint()..color = accent,
        );
        if (byWord) _dots(canvas, heard, x + w, y + 4.5, accent);
    }
    if (byWord && (style == 'glide' || style == 'classic')) {
      _drawPill(canvas, word, accent, style == 'glide', blend: blend);
    }
    if (style == 'ink' && byWord) {
      bar(middle, rest);
      bar(line(0, heard - x, y), _heardInk(accent, ink));
    } else {
      bar(middle, style == 'classic' || style == 'ink' ? accent : lit);
    }
  }

  @override
  bool shouldRepaint(_TilePainter old) =>
      old.style != style ||
      old.byWord != byWord ||
      old.page != page ||
      old.ink != ink ||
      old.accent != accent;
}

// Match the shape strengths and geometry in forkNarrationWordScript.
const _glideBand = .13;
const _glidePill = .30;
const _glideRing = .45;
const _classicPill = .24;
const _markerAlpha = .34;
const _lampBandAlpha = .17;
const _lampGlowAlpha = .45;
const _restAlpha = .35;

Color _heardInk(Color accent, Color ink) =>
    ink.computeLuminance() < .5 ? Color.lerp(accent, ink, .45)! : accent;

Rect _pad(Rect r, double x, double y) =>
    Rect.fromLTRB(r.left - x, r.top - y, r.right + x, r.bottom + y);

void _rounded(Canvas canvas, Rect r, double radius, Paint paint) => canvas
    .drawRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)), paint);

void _drawPill(
  Canvas canvas,
  Rect word,
  Color accent,
  bool glide, {
  BlendMode blend = BlendMode.srcOver,
}) {
  final pill = _pad(word, 4, 2);
  _rounded(
    canvas,
    pill,
    7,
    Paint()
      ..blendMode = blend
      ..color = accent.withValues(alpha: glide ? _glidePill : _classicPill),
  );
  if (glide) {
    _rounded(
      canvas,
      pill.deflate(.5),
      6.5,
      Paint()
        ..blendMode = blend
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = accent.withValues(alpha: _glideRing),
    );
  }
}

void _drawMarkerStroke(Canvas canvas, Rect bounds, double em, Paint paint) {
  final slant = math.min(em * .25, bounds.width * .4);
  final path = Path()
    ..moveTo(bounds.left + slant, bounds.top)
    ..lineTo(bounds.right, bounds.top)
    ..lineTo(bounds.right - slant, bounds.bottom)
    ..lineTo(bounds.left, bounds.bottom)
    ..close();
  canvas.drawPath(path, paint);
}

Rect _lampBounds(Rect word) => Rect.fromCenter(
  center: word.center,
  width: math.max(word.height * 3.2, word.width * 1.6),
  height: word.height * 1.6,
);

void _lampLight(
  Canvas canvas,
  Rect bounds,
  Color accent, {
  BlendMode blend = BlendMode.srcOver,
}) {
  final radius = bounds.height / 2;
  final glow = RadialGradient(
    colors: [
      accent.withValues(alpha: _lampGlowAlpha),
      accent.withValues(alpha: _lampGlowAlpha * .5),
      accent.withValues(alpha: 0),
    ],
    stops: const [0, .55, 1],
  ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius));
  // Stretch Flutter's circular gradient to the ellipse used by the page.
  canvas.save();
  canvas.translate(bounds.center.dx, bounds.center.dy);
  canvas.scale(bounds.width / bounds.height, 1);
  canvas.drawCircle(
    Offset.zero,
    radius,
    Paint()
      ..shader = glow
      ..blendMode = blend,
  );
  canvas.restore();
}

void _dots(
  Canvas canvas,
  double from,
  double to,
  double y,
  Color accent, {
  bool rtl = false,
}) {
  final paint = Paint()..color = accent.withValues(alpha: _restAlpha);
  final step = rtl ? -5.0 : 5.0;
  for (var x = from + (rtl ? -3 : 3); rtl ? x > to : x < to; x += step) {
    canvas.drawCircle(Offset(x, y), .75, paint);
  }
}

/// Holds the settings previews still while the sheet moves. A playing
/// preview repaints under the scrolling sheet every frame, and on Android a
/// changing web view there costs more than the scroll itself, so the sheet
/// [poke]s on every scroll and tab change and the previews play again once it
/// has been quiet for [settleDelay].
class ForkPreviewMotion {
  ForkPreviewMotion._();

  static const settleDelay = Duration(milliseconds: 500);
  static final ValueNotifier<bool> busy = ValueNotifier(false);
  static Timer? _settle;

  static void poke() {
    busy.value = true;
    _settle?.cancel();
    _settle = Timer(settleDelay, () => busy.value = false);
  }

  @visibleForTesting
  static void reset() {
    _settle?.cancel();
    _settle = null;
    busy.value = false;
  }
}

/// The settings preview's excerpt read aloud in [style]: each sentence in
/// turn, a pause on the last, then round again, painted with the same shapes
/// and strengths as the page (services/fork/narration_words.dart), so the
/// preview shows what the reader will do, sentence changes included.
class ForkReadAlongDemo extends StatefulWidget {
  const ForkReadAlongDemo({
    super.key,
    required this.sentences,
    required this.style,
    required this.byWord,
    required this.textStyle,
    required this.ink,
    required this.accent,
    required this.indent,
    required this.gap,
    required this.textAlign,
    required this.textDirection,
  });

  final List<String> sentences;
  final String style;
  final bool byWord;
  final TextStyle textStyle;
  final Color ink, accent;

  /// First-line indent and the space between paragraphs, in pixels.
  final double indent, gap;
  final TextAlign textAlign;
  final TextDirection textDirection;

  @override
  State<ForkReadAlongDemo> createState() => _ForkReadAlongDemoState();
}

class _ForkReadAlongDemoState extends State<ForkReadAlongDemo>
    with SingleTickerProviderStateMixin {
  double _elapsed = 0;

  // Play time banked before the last pause; the ticker restarts at zero.
  double _banked = 0;
  late final Ticker _ticker = createTicker((elapsed) {
    final now = _banked + elapsed.inMicroseconds / 1e6;
    // 60 a second is as smooth as the eye follows here; a 120 Hz screen
    // would otherwise paint every paragraph twice as often for nothing.
    if (now - _elapsed < _frameGap) return;
    _elapsed = now;
    _updateParagraphs();
  });
  static const _frameGap = 1 / 60 - .002;
  // Still until the first dependencies say otherwise.
  bool _still = true;

  @override
  void initState() {
    super.initState();
    ForkPreviewMotion.busy.addListener(_syncTicker);
    // Opening the sheet or coming back to its tab is itself a movement.
    ForkPreviewMotion.poke();
  }

  void _syncTicker() {
    final run = !_still && !ForkPreviewMotion.busy.value;
    if (run == _ticker.isActive) return;
    if (run) {
      _ticker.start();
    } else {
      _banked = _elapsed;
      _ticker.stop();
    }
  }

  _DemoLayout? _layout;
  List<String> _sentences = const [];
  List<_DemoParagraph> _paragraphs = const [];
  double _total = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _syncTicker();
  }

  @override
  void dispose() {
    ForkPreviewMotion.busy.removeListener(_syncTicker);
    _ticker.dispose();
    for (final paragraph in _paragraphs) {
      paragraph.dispose();
    }
    super.dispose();
  }

  void _layoutParagraphs(double width) {
    final layout = (
      width: width,
      indent: widget.indent,
      textStyle: widget.textStyle,
      align: widget.textAlign,
      direction: widget.textDirection,
      style: widget.style,
      byWord: widget.byWord,
      ink: widget.ink,
      accent: widget.accent,
    );
    if (_layout == layout && listEquals(_sentences, widget.sentences)) return;
    for (final paragraph in _paragraphs) {
      paragraph.dispose();
    }
    _layout = layout;
    _sentences = List.of(widget.sentences);
    var start = 0.0;
    _paragraphs = [];
    for (final (index, sentence) in _sentences.indexed) {
      final paragraph = _DemoParagraph(
        layout,
        sentence,
        start,
        first: index == 0,
      );
      _paragraphs.add(paragraph);
      start = paragraph.end;
    }
    _total = start + _DemoPainter.hold;
    _updateParagraphs();
  }

  void _updateParagraphs() {
    final time = _elapsed % _total;
    for (final (index, paragraph) in _paragraphs.indexed) {
      final last = index == _paragraphs.length - 1;
      final visible =
          time >= paragraph.start &&
          (last || time < paragraph.end + paragraph.fadeDuration);
      // Hold the final paint through the pause at the end of the excerpt.
      paragraph.time.value = visible
          ? (last ? math.min(time, paragraph.end) : time)
          : double.infinity;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _layoutParagraphs(box.maxWidth);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, paragraph) in _paragraphs.indexed) ...[
            if (index > 0) SizedBox(height: widget.gap),
            Semantics(
              label: paragraph.sentence,
              excludeSemantics: true,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: paragraph.normal.size,
                  painter: _DemoPainter(
                    paragraph: paragraph,
                    still: _still,
                    total: _total,
                    last: index == _paragraphs.length - 1,
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    },
  );
}

typedef _DemoLayout = ({
  double width,
  double indent,
  TextStyle textStyle,
  TextAlign align,
  TextDirection direction,
  String style,
  bool byWord,
  Color ink,
  Color accent,
});

class _DemoParagraph {
  _DemoParagraph(
    this.layout,
    this.sentence,
    this.start, {
    required this.first,
  }) {
    normal = _text(layout.ink);
    if (layout.style == 'lamp') {
      alternate = _text(layout.ink.withValues(alpha: forkReadAlongDimOpacity));
    } else if (layout.style == 'classic' ||
        (layout.style == 'ink' && !layout.byWord)) {
      // Classic uses the upstream accent, as does Ink trail by sentence.
      alternate = _text(layout.accent);
    }
    lines = _lines(from, to);
  }

  static const _lead = '…\u00a0';

  final _DemoLayout layout;
  final String sentence;
  final bool first;
  final double start;
  late final TextPainter normal;
  TextPainter? alternate;
  late final List<Rect> lines;
  final time = ValueNotifier(double.infinity);
  final _wordBoxes = <int, Rect?>{};
  double get fadeDuration =>
      layout.style == 'classic' || layout.style == 'ink' ? .42 : .28;
  late final double duration = layout.byWord
      ? (sentence.length / 15).clamp(1.6, 4.5)
      : 1.8;

  double get end => start + duration;
  int get from => (layout.indent > 0 ? 1 : 0) + (first ? _lead.length : 0);
  int get to => from + sentence.length;

  TextPainter _text(Color color) {
    final tp = TextPainter(
      text: TextSpan(
        style: layout.textStyle.copyWith(color: layout.ink),
        children: [
          if (layout.indent > 0) const WidgetSpan(child: SizedBox.shrink()),
          if (first)
            TextSpan(
              text: _lead,
              style: TextStyle(
                color: layout.style == 'lamp'
                    ? layout.ink.withValues(alpha: forkReadAlongDimOpacity)
                    : null,
              ),
            ),
          TextSpan(
            text: sentence,
            style: TextStyle(color: color),
          ),
        ],
      ),
      textAlign: layout.align,
      textDirection: layout.direction,
      maxLines: 4,
      ellipsis: '…',
    );
    if (layout.indent > 0) {
      tp.setPlaceholderDimensions([
        PlaceholderDimensions(
          size: Size(layout.indent, 0),
          alignment: PlaceholderAlignment.bottom,
        ),
      ]);
    }
    tp.layout(minWidth: layout.width, maxWidth: layout.width);
    return tp;
  }

  void dispose() {
    normal.dispose();
    alternate?.dispose();
    time.dispose();
  }

  List<Rect> _boxes(int a, int b) => [
    for (final box in normal.getBoxesForSelection(
      TextSelection(baseOffset: a, extentOffset: b),
    ))
      if (box.right - box.left >= .5) box.toRect(),
  ];

  List<Rect> _lines(int a, int b) {
    if (b <= a) return [];
    final out = <Rect>[];
    for (final rect in _boxes(a, b)) {
      final i = out.indexWhere((line) => _sameLine(line, rect));
      if (i < 0) {
        out.add(rect);
      } else {
        out[i] = out[i].expandToInclude(rect);
      }
    }
    return out;
  }

  (int, int) _wordAt(int k) {
    var a = k;
    if (sentence[a].trim().isEmpty) {
      while (a < sentence.length && sentence[a].trim().isEmpty) {
        a++;
      }
    } else {
      while (a > 0 && sentence[a - 1].trim().isNotEmpty) {
        a--;
      }
    }
    var b = a;
    while (b < sentence.length && sentence[b].trim().isNotEmpty) {
      b++;
    }
    return (a, b);
  }

  Rect? _wordBox((int, int) word) => _wordBoxes.putIfAbsent(
    word.$1,
    () => _lines(from + word.$1, from + word.$2).firstOrNull,
  );

  Rect? pillAt(int k, double frac, {required bool still}) {
    final word = _wordAt(k);
    final pill = _wordBox(word);
    if (pill == null || still) return pill;
    final age = (frac - word.$1 / sentence.length) * duration;
    if (age >= .2) return pill;
    var before = word.$1;
    while (before > 0 && sentence[before - 1].trim().isEmpty) {
      before--;
    }
    if (before == 0) return pill;
    final previous = _wordBox(_wordAt(before - 1));
    if (previous == null) return pill;
    return Rect.lerp(
      previous,
      pill,
      _DemoPainter.ease.transform((age / .2).clamp(0, 1)),
    );
  }
}

bool _sameLine(Rect a, Rect b) =>
    (a.center.dy - b.center.dy).abs() < math.max(4, b.height * .3) &&
    b.left <= a.right + b.height &&
    b.right >= a.left - b.height;

class _DemoPainter extends CustomPainter {
  _DemoPainter({
    required this.paragraph,
    required this.still,
    required this.total,
    required this.last,
  }) : super(repaint: still ? null : paragraph.time);

  static const hold = 1.1;
  static const ease = Cubic(.16, 1, .3, 1);

  final _DemoParagraph paragraph;
  final bool still, last;
  final double total;

  // Paint the cached glyphs in the requested colour without shaping again.
  void _tinted(Canvas canvas, Size size, List<Rect> boxes, Color color) {
    if (boxes.isEmpty) {
      paragraph.normal.paint(canvas, Offset.zero);
      return;
    }
    final bounds = Offset.zero & size;
    final tint = Path();
    for (final box in boxes) {
      tint.addRect(box);
    }
    final rest = Path.combine(
      PathOperation.difference,
      Path()..addRect(bounds),
      tint,
    );
    canvas.save();
    canvas.clipPath(rest, doAntiAlias: false);
    paragraph.normal.paint(canvas, Offset.zero);
    canvas.restore();
    canvas.save();
    canvas.clipPath(tint, doAntiAlias: false);
    canvas.saveLayer(
      bounds,
      Paint()..colorFilter = ColorFilter.mode(color, BlendMode.srcIn),
    );
    paragraph.normal.paint(canvas, Offset.zero);
    canvas.restore();
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final p = paragraph;
    final layout = p.layout;
    final style = layout.style;
    final time = still
        ? total -
              hold -
              (last ? p.duration * (1 - forkReadAlongStillProgress) : 0)
        : p.time.value;
    if (time == double.infinity) {
      (style == 'lamp' ? p.alternate! : p.normal).paint(canvas, Offset.zero);
      return;
    }
    final active = still ? last : time >= p.start && (last || time < p.end);
    final fade = !still && !active && time >= p.end
        ? time - p.end
        : double.infinity;
    final opacity = active
        ? 1.0
        : fade < .28
        ? 1 - ease.transform(fade / .28)
        : 0.0;
    final byWord = layout.byWord && active && p.sentence.isNotEmpty;
    final rtl = layout.direction == TextDirection.rtl;
    final frac = ((time - p.start) / p.duration).clamp(0.0, 1.0);
    final at = byWord
        ? math.min(p.sentence.length - 1e-6, frac * p.sentence.length)
        : 0.0;
    final k = at.floor();
    final cut = p.from + k;
    final accent = layout.accent;
    Paint shape(double alpha) =>
        Paint()..color = accent.withValues(alpha: alpha * opacity);

    // Draw over the preview paper and under the glyphs to preserve their contrast.
    if (opacity > 0) {
      if (style == 'glide' || style == 'lamp') {
        final lamp = style == 'lamp';
        final paint = shape(lamp ? _lampBandAlpha : _glideBand);
        for (final line in p.lines) {
          _rounded(canvas, _pad(line, lamp ? 4 : 3, 1), 6, paint);
        }
      }
      if (byWord &&
          (style == 'glide' || style == 'classic' || style == 'lamp')) {
        final pill = p.pillAt(k, frac, still: still);
        if (pill != null) {
          if (style == 'lamp') {
            _lampLight(canvas, _lampBounds(pill), accent);
          } else {
            _drawPill(canvas, pill, accent, style == 'glide');
          }
        }
      }
      if (style == 'marker' || style == 'pen') {
        final heard = byWord ? p._lines(p.from, cut) : p.lines;
        Rect? current;
        double? x;
        if (byWord) {
          final letter = p._boxes(cut, cut + 1).firstOrNull;
          if (letter != null) {
            x = rtl
                ? letter.right - (at - k) * letter.width
                : letter.left + (at - k) * letter.width;
            final index = heard.indexWhere((line) => _sameLine(line, letter));
            final partial = Rect.fromLTRB(
              rtl ? x : letter.left,
              letter.top,
              rtl ? letter.right : x,
              letter.bottom,
            );
            if (index < 0) {
              heard.add(partial);
            } else {
              heard[index] = heard[index].expandToInclude(partial);
            }
            final lineIndex = p.lines.indexWhere(
              (line) => _sameLine(line, letter),
            );
            if (lineIndex >= 0) current = p.lines[lineIndex];
          }
        }
        if (style == 'marker') {
          final em = layout.textStyle.fontSize ?? 16;
          final paint = shape(_markerAlpha);
          for (final line in heard) {
            _drawMarkerStroke(
              canvas,
              _pad(line, math.max(2.0, em * .2), 2),
              em,
              paint,
            );
          }
        } else {
          final paint = shape(1);
          for (final line in heard) {
            _rounded(
              canvas,
              Rect.fromLTRB(
                line.left,
                line.bottom - 1,
                line.right,
                line.bottom + 1.5,
              ),
              2,
              paint,
            );
          }
          if (current != null && x != null) {
            _dots(
              canvas,
              x,
              rtl ? current.left : current.right,
              current.bottom + .25,
              accent,
              rtl: rtl,
            );
          }
        }
      }
    }

    if (style == 'lamp') {
      (active ? p.normal : p.alternate!).paint(canvas, Offset.zero);
    } else if (active && p.alternate != null) {
      p.alternate!.paint(canvas, Offset.zero);
    } else if (style == 'ink' && byWord) {
      _tinted(
        canvas,
        size,
        p._boxes(p.from, cut + 1),
        _heardInk(accent, layout.ink),
      );
    } else if ((style == 'classic' || style == 'ink') && fade < .42) {
      final wordInk = style == 'ink' && layout.byWord;
      final from = wordInk ? _heardInk(accent, layout.ink) : accent;
      final f = fade / .42;
      _tinted(
        canvas,
        size,
        p._boxes(p.from, p.to),
        Color.lerp(
          from,
          layout.ink,
          wordInk ? 1 - math.pow(1 - f, 3).toDouble() : ease.transform(f),
        )!,
      );
    } else {
      p.normal.paint(canvas, Offset.zero);
    }
  }

  @override
  bool shouldRepaint(_DemoPainter old) =>
      old.paragraph != paragraph ||
      old.still != still ||
      old.total != total ||
      old.last != last;
}

/// A page turn drawn small: the page in the reader's colours with its text
/// as bars, caught part way through [kind] (none, slide, curl, flip, ripple).
class ForkPageTurnPainter extends CustomPainter {
  ForkPageTurnPainter({
    required this.kind,
    required this.page,
    required this.ink,
  });

  final String kind;
  final Color page, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final darkInk = ink.computeLuminance() < .5;
    // The page underneath, a shade apart from the one moving over it.
    final under = Color.lerp(page, ink, .08)!;
    final edge = Paint()..color = ink.withValues(alpha: .28);
    final shade = ink.withValues(alpha: darkInk ? .16 : .3);
    canvas.drawRect(Offset.zero & size, Paint()..color = page);

    void text(Rect r) {
      final bar = Paint()
        ..color = ink.withValues(alpha: .34)
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      final x0 = r.left + r.width * .16, x1 = r.right - r.width * .16;
      for (var i = 0; i < 4; i++) {
        final y = r.top + r.height * (.24 + i * .17);
        final end = i == 3 ? x0 + (x1 - x0) * .55 : x1;
        canvas.drawLine(Offset(x0, y), Offset(end, y), bar);
      }
    }

    void shadow(Rect r) => canvas.drawRect(
      r,
      Paint()
        ..shader = LinearGradient(
          colors: [shade, shade.withValues(alpha: 0)],
        ).createShader(r),
    );

    switch (kind) {
      case 'slide':
        // The next page sliding in over the last, its edge casting a shadow.
        canvas.drawRect(Offset.zero & size, Paint()..color = under);
        text(Rect.fromLTWH(-w * .45, 0, w, h));
        final x = w * .42;
        shadow(Rect.fromLTWH(x - 5, 0, 5, h).translate(5, 0));
        canvas.drawRect(Rect.fromLTWH(x, 0, w - x, h), Paint()..color = page);
        canvas.drawLine(Offset(x, 0), Offset(x, h), edge);
        text(Rect.fromLTWH(x, 0, w, h));
      case 'curl':
        // The corner lifted and folded back over the page.
        text(Offset.zero & size);
        final c = Offset(w * .52, h);
        final t = Offset(w, h * .34);
        canvas.drawPath(
          Path()
            ..moveTo(c.dx, c.dy)
            ..lineTo(t.dx, t.dy)
            ..lineTo(w, h)
            ..close(),
          Paint()..color = under,
        );
        final fold = Path()
          ..moveTo(c.dx, c.dy)
          ..quadraticBezierTo(w * .66, h * .52, t.dx, t.dy)
          ..quadraticBezierTo(w * .72, h * .62, c.dx, c.dy)
          ..close();
        canvas.drawShadow(fold, ink, 2, false);
        canvas.drawPath(fold, Paint()..color = Color.lerp(page, ink, .04)!);
        canvas.drawPath(
          fold,
          edge
            ..style = PaintingStyle.stroke
            ..strokeWidth = .8,
        );
      case 'flip':
        // The page turning on its left-edge spine, caught half way: its free
        // edge has lifted toward the reader and swung in to the middle, so
        // it looms taller there, and the next page shows beyond it.
        canvas.drawRect(Offset.zero & size, Paint()..color = under);
        text(Offset.zero & size);
        final free = w * .5;
        final leaf = Path()
          ..moveTo(0, h * .12)
          ..lineTo(free, -h * .04)
          ..quadraticBezierTo(free + w * .1, h * .5, free, h * 1.04)
          ..lineTo(0, h * .88)
          ..close();
        // Its shadow on the next page, deepest by the free edge.
        canvas.drawRect(
          Rect.fromLTWH(free, 0, w * .2, h),
          Paint()
            ..shader = LinearGradient(
              colors: [shade, shade.withValues(alpha: 0)],
            ).createShader(Rect.fromLTWH(free, 0, w * .2, h)),
        );
        canvas.drawPath(leaf, Paint()..color = page);
        canvas.save();
        canvas.clipPath(leaf);
        // Its lines fan out with the perspective.
        final bar = Paint()
          ..color = ink.withValues(alpha: .34)
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
        for (var i = 0; i < 4; i++) {
          final f = (i - 1.5) / 1.5;
          final y0 = h * .5 + f * h * .25;
          final y1 = h * .5 + f * h * .34;
          final end = i == 3 ? .6 : .88;
          canvas.drawLine(
            Offset(w * .08, y0 + (y1 - y0) * .1),
            Offset(free * end, y0 + (y1 - y0) * end),
            bar,
          );
        }
        // Turned away from the light toward its free edge.
        canvas.drawRect(
          Rect.fromLTWH(0, 0, free + w * .1, h),
          Paint()
            ..shader = LinearGradient(
              colors: [shade.withValues(alpha: 0), shade],
              stops: const [.35, 1],
            ).createShader(Rect.fromLTWH(0, 0, free + w * .1, h)),
        );
        canvas.restore();
        canvas.drawPath(
          leaf,
          edge
            ..style = PaintingStyle.stroke
            ..strokeWidth = .8,
        );
      case 'ripple':
        // A ring spreading from where the page was touched, the next page
        // surfacing inside it.
        text(Offset.zero & size);
        final origin = Offset(w * .62, h * .58);
        final radius = h * .3;
        final inside = Rect.fromCircle(center: origin, radius: radius);
        canvas.save();
        canvas.clipPath(Path()..addOval(inside));
        canvas.drawRect(Offset.zero & size, Paint()..color = under);
        text(Rect.fromLTWH(-w * .12, h * .08, w, h));
        canvas.restore();
        for (final (r, a, sw) in [
          (radius, .32, 1.6),
          (radius + 5, .18, 1.2),
          (radius + 10, .08, 1.0),
        ]) {
          canvas.drawCircle(
            origin,
            r,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = sw
              ..color = ink.withValues(alpha: a),
          );
        }
      default:
        // No animation: the page as it is.
        text(Offset.zero & size);
    }
  }

  @override
  bool shouldRepaint(ForkPageTurnPainter old) =>
      old.kind != kind || old.page != page || old.ink != ink;
}
