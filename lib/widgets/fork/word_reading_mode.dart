import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../services/player_settings.dart';
import '../../services/scoped_prefs.dart';
import 'web_view_extent.dart';

/// Word mode (speed reading) for the e-reader: the sentence mode's split of
/// the book shown one word at a time, its focus letter held still between
/// guide marks (or the word centred). The reader keeps the place and the
/// gestures; this owns the settings, the timing, the paint call and the
/// settings panel.
///
/// The mode itself is never saved: speed reading is picked per sitting and
/// every book opens on Standard. Its pace and look are kept for next time.
class ForkWordMode {
  /// Whether word mode is showing.
  bool on = false;

  /// The word shown within the current sentence. [lastIndex] stands for the
  /// last word before the sentence's words are known; readers clamp it.
  int index = 0;
  static const lastIndex = 1 << 30;

  int wpm = 300;
  String focus = 'red';
  String marks = 'lines';
  String position = 'middle';

  /// 'focus' holds the focus letter still; 'center' centres the whole word.
  String align = 'focus';

  static const _kWpm = 'ereader_word_wpm';
  static const _kFocus = 'ereader_word_focus';
  static const _kMarks = 'ereader_word_marks';
  static const _kPosition = 'ereader_word_position';
  static const _kAlign = 'ereader_word_align';

  static const minWpm = 100;
  static const maxWpm = 1000;
  static const _positions = {'high': 0.33, 'middle': 0.5, 'low': 0.66};

  static const _red = Color(0xFFE5484D);

  /// Focus letter colours. 'accent' is the app's own colour and 'plain' the
  /// text colour, for no highlight at all.
  static const _focusColors = <String, Color?>{
    'red': _red,
    'amber': Color(0xFFF5A524),
    'green': Color(0xFF30A46C),
    'blue': Color(0xFF3E8BFF),
    'accent': null,
    'plain': null,
  };

  /// How strongly the guide marks show over the text colour.
  static const _markAlpha = 0.25;

  Future<void> load() async {
    wpm = (await ScopedPrefs.getInt(_kWpm) ?? 300).clamp(minWpm, maxWpm);
    final f = await ScopedPrefs.getString(_kFocus);
    if (f != null && _focusColors.containsKey(f)) focus = f;
    final m = await ScopedPrefs.getString(_kMarks);
    if (m == 'ticks' || m == 'none') marks = m!;
    final p = await ScopedPrefs.getString(_kPosition);
    if (p != null && _positions.containsKey(p)) position = p;
    if (await ScopedPrefs.getString(_kAlign) == 'center') align = 'center';
  }

  /// The next speed in 50 wpm steps, up ([dir] 1) or down (-1), landing on
  /// a round number from any older in-between value.
  int wpmStep(int dir) {
    final next = dir > 0 ? (wpm ~/ 50 + 1) * 50 : ((wpm + 49) ~/ 50 - 1) * 50;
    return next.clamp(minWpm, maxWpm);
  }

  Future<void> setWpm(int value) async {
    wpm = value.clamp(minWpm, maxWpm);
    await ScopedPrefs.setInt(_kWpm, wpm);
  }

  Future<void> setLook({String? focus, String? marks, String? position, String? align}) async {
    if (focus != null) {
      this.focus = focus;
      await ScopedPrefs.setString(_kFocus, focus);
    }
    if (marks != null) {
      this.marks = marks;
      await ScopedPrefs.setString(_kMarks, marks);
    }
    if (position != null) {
      this.position = position;
      await ScopedPrefs.setString(_kPosition, position);
    }
    if (align != null) {
      this.align = align;
      await ScopedPrefs.setString(_kAlign, align);
    }
  }

  /// The words of [text], split on whitespace.
  static List<String> splitWords(String text) => text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  /// How long the shown word of [words] stays, in milliseconds.
  int msFor(List<String> words) {
    if (words.isEmpty) return 600;
    return (60000 / wpm * hold(words[index.clamp(0, words.length - 1)])).round();
  }

  /// How many beats [w] stays for. Long words and the ends of clauses and
  /// sentences hold a little longer, so the pace reads rather than ticks.
  static double hold(String w) {
    var f = 1.0;
    final bare = w.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    if (bare.length > 8) f += 0.3;
    if (bare.length > 12) f += 0.3;
    final end = w.replaceAll(RegExp(r'''["'”’)\]]+$'''), '');
    if (RegExp(r'[.!?…]$').hasMatch(end)) {
      f += 1.0;
    } else if (RegExp(r'[,;:—–]$').hasMatch(end)) {
      f += 0.5;
    }
    return f;
  }

  /// The letter the eye lands on: a little left of the middle, as speed
  /// readers place it. Leading and trailing quotes and brackets are skipped.
  static int pivot(String word) {
    final chars = word.characters.toList();
    final letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
    var start = 0;
    while (start < chars.length - 1 && !letter.hasMatch(chars[start])) {
      start++;
    }
    var end = chars.length;
    while (end > start + 1 && !letter.hasMatch(chars[end - 1])) {
      end--;
    }
    final n = end - start;
    final offset = n <= 1 ? 0 : n <= 5 ? 1 : n <= 9 ? 2 : n <= 13 ? 3 : 4;
    return start + offset;
  }

  /// The focus letter's colour for [id] over text coloured [fg].
  static Color focusColor(String id, Color fg, Color accent) {
    if (id == 'plain') return fg;
    if (id == 'accent' || PlayerSettings.einkMode) return accent;
    return _focusColors[id] ?? _red;
  }

  /// [c] as a CSS colour for the web view.
  static String css(Color c) =>
      'rgba(${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()},${c.a.toStringAsFixed(2)})';

  /// The page script that paints the current word of [words] (fork/word-view.js).
  String paintScript(
    List<String> words, {
    required Color bg,
    required Color fg,
    required Color accent,
    required String family,
    required double fontSize,
  }) {
    final word = words[index.clamp(0, words.length - 1)];
    final at = pivot(word);
    final chars = word.characters.toList();
    final opts = {
      'bg': css(bg),
      'color': css(fg),
      'dim': css(fg.withValues(alpha: _markAlpha)),
      'pivot': css(focusColor(focus, fg, accent)),
      'marks': marks,
      'pos': _positions[position] ?? 0.5,
      'align': align,
      'family': family,
      'size': (fontSize * 2.2).round(),
    };
    return 'window.absorbForkWord && absorbForkWord('
        '${jsonEncode(chars.take(at).join())}, ${jsonEncode(chars[at])}, '
        '${jsonEncode(chars.skip(at + 1).join())}, ${jsonEncode(opts)})';
  }

  /// The − / wpm / + stepper for the reader's bottom bar.
  List<Widget> wpmControls(Color fg, Color fgDim, ValueChanged<int> onChange) => [
        IconButton(
          tooltip: ForkWordText.slower,
          onPressed: wpm <= minWpm ? null : () => onChange(wpmStep(-1)),
          icon: Icon(Icons.remove_rounded, color: fgDim),
        ),
        Text('$wpm wpm',
            style: TextStyle(color: fg, fontSize: 13, fontFeatures: const [ui.FontFeature.tabularFigures()])),
        IconButton(
          tooltip: ForkWordText.faster,
          onPressed: wpm >= maxWpm ? null : () => onChange(wpmStep(1)),
          icon: Icon(Icons.add_rounded, color: fgDim),
        ),
        const SizedBox(width: 4),
      ];

  /// The Reading tab's Standard / Sentence / Word picker. [mode] is 'none',
  /// 'sentence' or 'word'.
  static Widget modePicker(String mode, ValueChanged<String> onPick) => SizedBox(
        width: double.infinity,
        child: SegmentedButton<String>(
          segments: const [
            ButtonSegment(
                value: 'none', icon: Icon(Icons.auto_stories_outlined, size: 18), label: Text(ForkWordText.standard)),
            ButtonSegment(
                value: 'sentence', icon: Icon(Icons.short_text_rounded, size: 18), label: Text(ForkWordText.sentence)),
            ButtonSegment(value: 'word', icon: Icon(Icons.bolt_rounded, size: 18), label: Text(ForkWordText.word)),
          ],
          selected: {mode},
          showSelectedIcon: false,
          onSelectionChanged: (sel) => onPick(sel.first),
        ),
      );

  /// Word mode's settings: a live preview on top, then its pace, the page
  /// theme (the same setting as the Page tab's, here so its look with the
  /// focus letter can be seen), focus letter, marks, alignment and position.
  /// [refresh] redraws the sheet; [onWpm] tells the reader the pace changed.
  Widget settings({
    required BuildContext context,
    required Widget Function(String) section,
    required Color pageBg,
    required Color pageFg,
    required List<({String id, String label, Color bg, Color fg})> themes,
    required String pickedTheme,
    required Future<void> Function(String id) onTheme,
    required VoidCallback onWpm,
    required VoidCallback onLook,
    required VoidCallback refresh,
  }) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final accent = cs.primary;

    void look({String? focus, String? marks, String? position, String? align}) {
      setLook(focus: focus, marks: marks, position: position, align: align).then((_) {
        onLook();
        if (context.mounted) refresh();
      });
    }

    void step(int dir) {
      final next = wpmStep(dir);
      if (next == wpm) return;
      setWpm(next).then((_) {
        onWpm();
        if (context.mounted) refresh();
      });
    }

    Widget swatch({
      required bool selected,
      required VoidCallback onTap,
      required Widget child,
      required Color fill,
      required String label,
    }) =>
        Semantics(
          button: true,
          selected: selected,
          label: label,
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: selected ? accent : cs.outlineVariant, width: selected ? 2.5 : 1),
              ),
              child: child,
            ),
          ),
        );

    Widget speedHalf(int dir) {
      final enabled = wpmStep(dir) != wpm;
      return Expanded(
        child: Semantics(
          button: true,
          enabled: enabled,
          label: dir < 0 ? ForkWordText.slower : ForkWordText.faster,
          child: InkWell(
            onTap: enabled ? () => step(dir) : null,
            child: Align(
              alignment: dir < 0 ? Alignment.centerLeft : Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Icon(dir < 0 ? Icons.remove_rounded : Icons.add_rounded,
                    size: 26, color: enabled ? cs.onSurface : cs.onSurface.withValues(alpha: 0.3)),
              ),
            ),
          ),
        ),
      );
    }

    Widget segments(Map<String, String> options, String selected, ValueChanged<String> onPick) => SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            segments: [
              for (final e in options.entries) ButtonSegment(value: e.key, label: Text(e.value)),
            ],
            selected: {selected},
            showSelectedIcon: false,
            onSelectionChanged: (sel) => onPick(sel.first),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ForkWordPreview(
          sample: ForkWordText.previewSample,
          bg: pageBg,
          fg: pageFg,
          focus: focusColor(focus, pageFg, accent),
          marks: marks,
          centered: align == 'center',
          wpm: wpm,
          border: cs.outlineVariant,
        ),
        const SizedBox(height: 12),
        Material(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: 76,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Row(children: [speedHalf(-1), speedHalf(1)]),
                IgnorePointer(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('$wpm',
                        style: tt.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700, fontFeatures: const [ui.FontFeature.tabularFigures()])),
                    Text(ForkWordText.wpmLabel, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  ]),
                ),
              ],
            ),
          ),
        ),
        section(ForkWordText.theme),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final p in themes)
              swatch(
                selected: pickedTheme == p.id,
                onTap: () => onTheme(p.id).then((_) {
                  if (context.mounted) refresh();
                }),
                label: p.label,
                fill: p.bg,
                child: Text('Aa', style: TextStyle(color: p.fg, fontSize: 16, fontWeight: FontWeight.w500)),
              ),
          ],
        ),
        section(ForkWordText.focusLetter),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final id in _focusColors.keys)
              swatch(
                selected: focus == id,
                onTap: () => look(focus: id),
                label: ForkWordText.focusNames[id] ?? id,
                fill: pageBg,
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: 'a', style: TextStyle(color: pageFg)),
                    TextSpan(text: 'b', style: TextStyle(color: focusColor(id, pageFg, accent))),
                    TextSpan(text: 'c', style: TextStyle(color: pageFg)),
                  ]),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
        section(ForkWordText.marks),
        segments(const {'lines': ForkWordText.marksLines, 'ticks': ForkWordText.marksTicks, 'none': ForkWordText.marksNone},
            marks, (v) => look(marks: v)),
        section(ForkWordText.alignTitle),
        segments(const {'focus': ForkWordText.alignFocus, 'center': ForkWordText.alignCenter}, align,
            (v) => look(align: v)),
        section(ForkWordText.position),
        segments(const {'high': ForkWordText.positionHigh, 'middle': ForkWordText.positionMiddle, 'low': ForkWordText.positionLow},
            position, (v) => look(position: v)),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Word mode's text. Plain constants until upstream takes the feature.
abstract final class ForkWordText {
  static const standard = 'Standard';
  static const sentence = 'Sentence';
  static const word = 'Word';
  static const hint = 'Speed reading: one word at a time, at a steady pace. '
      'Books still open on Standard; your speed and look are kept.';
  static const wpmLabel = 'Words per minute';
  static const slower = 'Slower';
  static const faster = 'Faster';
  static const theme = 'Theme';
  static const focusLetter = 'Focus letter';
  static const focusNames = {
    'red': 'Red',
    'amber': 'Amber',
    'green': 'Green',
    'blue': 'Blue',
    'accent': 'App color',
    'plain': 'No highlight',
  };
  static const marks = 'Focus marks';
  static const marksLines = 'Lines';
  static const marksTicks = 'Ticks';
  static const marksNone = 'None';
  static const alignTitle = 'Line up on';
  static const alignFocus = 'Focus letter';
  static const alignCenter = 'Center';
  static const position = 'Position';
  static const positionHigh = 'Higher';
  static const positionMiddle = 'Middle';
  static const positionLow = 'Lower';
  static const previewSample = 'Word mode shows one word at a time, so your eyes stay still and the book comes to you.';
}

/// Word mode in miniature: the sample sentence flashes by word by word with
/// the chosen colours, marks and pace, so a change shows before you read.
class ForkWordPreview extends StatefulWidget {
  final String sample;
  final Color bg;
  final Color fg;
  final Color focus;
  final String marks;

  /// The whole word centred rather than held by its focus letter.
  final bool centered;
  final int wpm;
  final Color border;
  const ForkWordPreview({
    super.key,
    required this.sample,
    required this.bg,
    required this.fg,
    required this.focus,
    required this.marks,
    required this.centered,
    required this.wpm,
    required this.border,
  });

  @override
  State<ForkWordPreview> createState() => _ForkWordPreviewState();
}

class _ForkWordPreviewState extends State<ForkWordPreview> {
  late List<String> _words;
  int _at = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _words = ForkWordMode.splitWords(widget.sample);
    _arm();
  }

  @override
  void didUpdateWidget(ForkWordPreview old) {
    super.didUpdateWidget(old);
    if (old.sample != widget.sample) {
      _words = ForkWordMode.splitWords(widget.sample);
      _at = 0;
    }
    if (old.wpm != widget.wpm) _arm();
  }

  void _arm() {
    _timer?.cancel();
    if (_words.isEmpty || PlayerSettings.einkMode) return;
    // The reader's own holds, plus a beat before the sample starts over.
    var f = ForkWordMode.hold(_words[_at]);
    if (_at == _words.length - 1) f += 2;
    _timer = Timer(Duration(milliseconds: (60000 / widget.wpm * f).round()), () {
      if (!mounted) return;
      setState(() => _at = (_at + 1) % _words.length);
      _arm();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final word = _words.isEmpty ? '' : _words[_at];
    final chars = word.characters.toList();
    final pivot = chars.isEmpty ? 0 : ForkWordMode.pivot(word);
    final style = TextStyle(color: widget.fg, fontSize: 34, height: 1.2, fontWeight: FontWeight.w500);
    final mark = widget.fg.withValues(alpha: ForkWordMode._markAlpha);
    final lines = widget.marks == 'lines';
    final ticks = widget.marks != 'none';
    Widget tick() => Container(width: 2, height: 12, color: ticks ? mark : Colors.transparent);
    Widget line() => Container(height: 1, color: lines ? mark : Colors.transparent);
    final before = chars.take(pivot).join();
    final focus = chars.isEmpty ? '' : chars[pivot];
    final after = chars.skip(pivot + 1).join();
    return Container(
      height: 160,
      decoration: BoxDecoration(
        color: widget.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: widget.border),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: SizedBox(
        height: 118,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Stack(alignment: Alignment.topCenter, children: [line(), tick()]),
            if (widget.centered)
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: before),
                  TextSpan(text: focus, style: TextStyle(color: widget.focus)),
                  TextSpan(text: after),
                ]),
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.center,
                style: style,
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(before,
                        textAlign: TextAlign.right, maxLines: 1, softWrap: false, overflow: TextOverflow.visible, style: style),
                  ),
                  Text(focus, style: style.copyWith(color: widget.focus)),
                  Expanded(
                    child: Text(after,
                        textAlign: TextAlign.left, maxLines: 1, softWrap: false, overflow: TextOverflow.visible, style: style),
                  ),
                ],
              ),
            Stack(alignment: Alignment.bottomCenter, children: [line(), tick()]),
          ],
        ),
      ),
    );
  }
}

/// [logical] cut for the reader's web view: whole screen pixels that are
/// also (close to) whole CSS pixels. See [forkWebViewExtent].
double forkWholePixels(double logical, BuildContext context) =>
    forkWebViewExtent(logical, MediaQuery.devicePixelRatioOf(context));

/// The page curl lays its picture of the page over the area left inside its
/// inset, which is where the web view sits upstream. The fork cuts the web
/// view to whole pixels ([forkWholePixels]), so the curl layer is cut by the
/// same amount; otherwise the picture is stretched a pixel wider and taller
/// than the page and the text shifts when the live page replaces it.
extension ForkWholePixelLayer on Widget {
  Widget forkWholePixelLayer(EdgeInsets inset) => LayoutBuilder(
        builder: (context, cons) {
          final w = cons.maxWidth - inset.horizontal;
          final h = cons.maxHeight - inset.vertical;
          return Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: cons.maxWidth - w + forkWholePixels(w, context),
              height: cons.maxHeight - h + forkWholePixels(h, context),
              child: _ForkPixelSnap(inset: inset, pixelRatio: MediaQuery.devicePixelRatioOf(context), child: this),
            ),
          );
        },
      );
}

/// Paints its child moved by under a pixel, so the picture's corner (the
/// child's origin plus [inset]) sits on a whole screen pixel. Android places
/// the web view on whole pixels, rounding a half up (36.5 to 37); a picture
/// left half a pixel off is softer than the page and seems to shift when
/// the live page replaces it.
class _ForkPixelSnap extends SingleChildRenderObjectWidget {
  const _ForkPixelSnap({required this.inset, required this.pixelRatio, super.child});

  final EdgeInsets inset;
  final double pixelRatio;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderForkPixelSnap(inset, pixelRatio);

  @override
  void updateRenderObject(BuildContext context, _RenderForkPixelSnap renderObject) {
    renderObject
      ..inset = inset
      ..pixelRatio = pixelRatio
      ..markNeedsPaint();
  }
}

class _RenderForkPixelSnap extends RenderProxyBox {
  _RenderForkPixelSnap(this.inset, this.pixelRatio);

  EdgeInsets inset;
  double pixelRatio;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (pixelRatio <= 0) return context.paintChild(child, offset);
    final at = localToGlobal(Offset(inset.left, inset.top)) * pixelRatio;
    final nudge = Offset(at.dx.roundToDouble() - at.dx, at.dy.roundToDouble() - at.dy) / pixelRatio;
    context.paintChild(child, offset + nudge);
  }
}
