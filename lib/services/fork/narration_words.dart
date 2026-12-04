// Fork-owned: read along highlight styles on a narrated EPUB.
//
// A read-along EPUB (or a timing index) times whole sentences, so upstream's
// narration script lights one sentence at a time. This adds BookOrbit 3.9's
// highlight styles (Glide, Marker, Underline, Lamplight, Ink trail) beside
// upstream's coloured sentence (Classic). By word, the sentence's time is spread
// over its text by character share, the same guess the transcript path makes
// inside a Whisper segment, and the mark moves on every frame between the
// reader's ticks. Shapes (bands, the word pill, underlines, the glow) are a
// layer of elements over the page; text colour uses the browser's own
// highlights. The book's markup is left alone. A browser without the CSS
// Custom Highlight API (iOS before 17.2) and e-ink keep upstream's look. See
// FORK_NOTES.md.

import 'dart:convert';
import 'dart:math';

import '../media_overlay.dart';
import '../scoped_prefs.dart';

export 'read_along_calm.dart';

const forkReadAlongStillProgress = .55;
const forkReadAlongDimOpacity = .55;

/// How read along marks its place on a narrated book, after BookOrbit 3.9's
/// reader: `classic` (upstream's coloured sentence), `glide`, `marker` and
/// `pen` (Marker and Underline), `lamp` (Lamplight) and `ink` (Ink trail).
class ForkReadAlongStyle {
  ForkReadAlongStyle._();

  static const _key = 'fork_read_along_style';
  static const values = ['classic', 'glide', 'marker', 'pen', 'lamp', 'ink'];

  /// The style in use; `classic` until [load] has read the saved one.
  static String current = 'classic';

  static bool followsWords(String style, bool byWord) =>
      style == 'lamp' || byWord;

  static Future<void> load() async {
    final saved = await ScopedPrefs.getString(_key);
    current = values.contains(saved) ? saved! : 'classic';
  }

  static Future<void> set(String style) async {
    if (!values.contains(style)) return;
    current = style;
    await ScopedPrefs.setString(_key, style);
  }
}

/// One word of a word-level read along: its element id in the page and
/// when it is read, in the same file time as its sentence clip.
class ForkTimedWord {
  const ForkTimedWord(this.id, this.begin, this.end);
  final String id;
  final double begin;
  final double end;
}

// A word-level read along (BookOrbit's "Word" highlighting, made by the
// Storyteller aligner) times every word as its own clip, id
// `<chapter>-s<sentence>-w<word>` inside the sentence `<chapter>-s<sentence>`.
final _wordClipId = RegExp(r'^(.+-s\d+)-w\d+$');
final _sentenceWords = Expando<List<ForkTimedWord>>('fork sentence words');

/// The words of sentence [clip] with their own timings, when the read along
/// timed each word; null for one timed by sentence.
List<ForkTimedWord>? forkTimedWords(OverlayClip clip) => _sentenceWords[clip];

/// [overlay] with each sentence of a word-level read along made one clip
/// again, so the reader's sentence styles, page following and sentence view
/// work on sentences, and the words' own timings kept beside them for the
/// word mark. A read along timed by sentence comes back as it is.
MediaOverlay forkSentenceTimedWords(MediaOverlay overlay) {
  if (!overlay.clips.any(
    (c) => c.fragment != null && _wordClipId.hasMatch(c.fragment!),
  )) {
    return overlay;
  }
  final rows = <List<Object?>>[];
  final groups = <List<ForkTimedWord>?>[];
  OverlayClip? head;
  String? sentence;
  List<ForkTimedWord>? words;
  void flush() {
    final h = head, w = words;
    if (h == null || w == null) return;
    rows.add([
      h.section,
      h.textHref,
      sentence,
      h.track,
      w.first.begin,
      w.map((x) => x.end).reduce(max),
    ]);
    groups.add(w);
    head = null;
    words = null;
  }

  for (final c in overlay.clips) {
    final id = c.fragment;
    final s = id == null ? null : _wordClipId.firstMatch(id)?.group(1);
    final h = head;
    if (s != null &&
        h != null &&
        s == sentence &&
        c.textHref == h.textHref &&
        c.track == h.track) {
      words!.add(ForkTimedWord(id!, c.begin, c.end));
      continue;
    }
    flush();
    if (s == null) {
      rows.add([c.section, c.textHref, c.fragment, c.track, c.begin, c.end]);
      groups.add(null);
      continue;
    }
    head = c;
    sentence = s;
    words = [ForkTimedWord(id!, c.begin, c.end)];
  }
  flush();
  final json = overlay.toJson()..['clips'] = rows;
  final grouped = MediaOverlay.fromJson(json);
  if (grouped == null || grouped.clips.length != groups.length) return overlay;
  for (var i = 0; i < groups.length; i++) {
    final g = groups[i];
    if (g != null) _sentenceWords[grouped.clips[i]] = g;
  }
  return grouped;
}

/// The word being read at [local] seconds of its file in [words] and how far
/// through it the voice is (0-1); between words, the next one at its start.
({ForkTimedWord word, double progress})? forkWordAt(
  List<ForkTimedWord> words,
  double local,
) {
  if (words.isEmpty) return null;
  for (final w in words) {
    if (local < w.begin) return (word: w, progress: 0);
    if (local < w.end) {
      final span = w.end - w.begin;
      return (word: w, progress: span > 0 ? (local - w.begin) / span : 1);
    }
  }
  return (word: words.last, progress: 1);
}

/// The words of a sentence from the one being read at [local] seconds of its
/// file on, as `[id, start, end]` in seconds of real time from now at
/// [speed], for the page to move the mark on its own between the reader's
/// ticks. At most [limit] words.
List<List<Object>> forkWordSchedule(
  List<ForkTimedWord> words,
  double local,
  double speed, {
  int limit = 40,
}) {
  final at = forkWordAt(words, local);
  if (at == null) return const [];
  final rate = speed > 0 ? speed : 1.0;
  final from = words.indexOf(at.word);
  double secs(double t) =>
      double.parse(((t - local) / rate).toStringAsFixed(3));
  return [
    for (final w in words.skip(from).take(limit))
      [w.id, secs(w.begin), secs(w.end)],
  ];
}

/// How far through [clip] of [overlay] the words being heard are, at
/// [heard] seconds on the book's timeline, or -1 to follow by sentence. A
/// clip's times count from the start of its own audio file. A small lead,
/// as the transcript's word mode has, so the colour doesn't trail the voice.
double forkNarrationWordFill({
  required bool wordMode,
  required MediaOverlay overlay,
  required OverlayClip clip,
  required double heard,
  required double speed,
}) {
  if (!wordMode) return -1;
  final span = clip.end - clip.begin;
  if (span <= 0) return 1;
  final tracks = overlay.tracks;
  final trackStart = clip.track >= 0 && clip.track < tracks.length
      ? tracks[clip.track].start
      : 0.0;
  final local = heard - trackStart;
  return ((local + 0.15 * speed - clip.begin) / span).clamp(0.0, 1.0);
}

/// How much of [clip] goes by each second while playing at [speed], so the
/// page can move the mark between the reader's ticks; 0 while paused.
double forkNarrationWordRate({
  required OverlayClip clip,
  required bool playing,
  required double speed,
}) {
  final span = clip.end - clip.begin;
  if (!playing || span <= 0) return 0;
  return speed / span;
}

/// Stops (or lets go again) the read along mark sliding between words, for
/// while a sheet opens over the page and is up.
String forkNarrationCalmSource(bool on) =>
    'window.__absorbMO && __absorbMO.calm && __absorbMO.calm($on)';

/// Lights sentence [id] of [href] in highlight [style] (see
/// `ForkReadAlongStyle`), marking the word [fill] of the way through its text
/// (-1: following by sentence), moving on by [rate] of the sentence a second
/// until the next call. Answers as upstream's `MO.show` does.
String forkNarrationShowSource(
  String href,
  String id,
  double fill,
  String style, {
  double rate = 0,
}) {
  final h = jsonEncode(href), i = jsonEncode(id), st = jsonEncode(style);
  final f = fill.toStringAsFixed(4), r = rate.toStringAsFixed(5);
  return 'window.__absorbMO ? (__absorbMO.showWords ? '
      '__absorbMO.showWords($h, $i, $f, $st, $r) : __absorbMO.show($h, $i)) : ""';
}

/// Lights sentence [id] of [href] and marks its words on their own timings:
/// [schedule] from [forkWordSchedule], run on by the page while [rate] (of
/// the sentence a second) is above 0. Where the page can't place a word it
/// marks [fill] by character share and moves on by [rate], as
/// [forkNarrationShowSource] does; on an older script it is that call.
String forkNarrationShowTimedSource(
  String href,
  String id,
  List<List<Object>> schedule,
  double rate,
  double fill,
  String style,
) {
  final h = jsonEncode(href),
      i = jsonEncode(id),
      w = jsonEncode(schedule),
      st = jsonEncode(style);
  final f = fill.toStringAsFixed(4), r = rate.toStringAsFixed(5);
  return 'window.__absorbMO ? (__absorbMO.showTimed ? '
      '__absorbMO.showTimed($h, $i, $w, $r, $f, $st) : __absorbMO.showWords ? '
      '__absorbMO.showWords($h, $i, $f, $st, $r) : __absorbMO.show($h, $i)) : ""';
}

/// What `_narrationTick` evaluates for [clip] of [overlay] at [heard]
/// seconds: the sentence lit in the chosen style, by word when [wordMode],
/// moving on between ticks while [playing] at [speed].
///
/// [calm]: the reader's menu or a sheet is up, so the mark jumps instead of
/// sliding while they animate (see [forkNarrationCalmSource]).
String forkNarrationShow(
  MediaOverlay overlay,
  OverlayClip clip,
  double heard,
  bool wordMode,
  bool playing,
  double speed, {
  bool calm = false,
}) =>
    '${forkNarrationCalmSource(calm)}; '
    '${_forkNarrationShowSource(overlay, clip, heard, wordMode, playing, speed)}';

String _forkNarrationShowSource(
  MediaOverlay overlay,
  OverlayClip clip,
  double heard,
  bool wordMode,
  bool playing,
  double speed,
) {
  final style = ForkReadAlongStyle.current;
  final timed = forkTimedWords(clip);
  if (timed != null &&
      timed.isNotEmpty &&
      ForkReadAlongStyle.followsWords(style, wordMode)) {
    final tracks = overlay.tracks;
    final trackStart = clip.track >= 0 && clip.track < tracks.length
        ? tracks[clip.track].start
        : 0.0;
    final fill = forkNarrationWordFill(
      wordMode: true,
      overlay: overlay,
      clip: clip,
      heard: heard,
      speed: speed,
    );
    return forkNarrationShowTimedSource(
      clip.textHref,
      clip.fragment ?? '',
      forkWordSchedule(timed, heard - trackStart, speed),
      forkNarrationWordRate(
        clip: clip,
        playing: playing && speed > 0,
        speed: speed,
      ),
      fill,
      style,
    );
  }
  final fill = forkNarrationWordFill(
    wordMode: ForkReadAlongStyle.followsWords(style, wordMode),
    overlay: overlay,
    clip: clip,
    heard: heard,
    speed: speed,
  );
  return forkNarrationShowSource(
    clip.textHref,
    clip.fragment ?? '',
    fill,
    style,
    rate: forkNarrationWordRate(clip: clip, playing: playing, speed: speed),
  );
}

/// Appended to upstream's script body after the timing index script, inside
/// its function. Upstream's body redefines every function it wraps on each
/// install, so wrapping again never stacks.
const String forkNarrationWordScript =
    r'''
  var wbase = { clear: MO.clear, css: MO.css };
  var wordInterpolationMs = 400;
  // The marks ease between places over a fifth of a second; starting a
  // word a little early keeps that from reading as late.
  var timedLead = 0.08;
  MO.hlStyle = MO.hlStyle || 'classic';
  MO.wordMode = MO.wordMode || false;
  MO.hlOk = !!(window.Highlight && window.CSS && window.CSS.highlights);
  MO.hlStyles = ['classic', 'glide', 'marker', 'pen', 'lamp', 'ink'];
  MO.hlNames = ['absorb-mo-heard', 'absorb-mo-fade'];
  MO.reduce = !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
  // While a sheet is over the page the mark jumps instead of sliding. Any
  // animation in the web view makes Android redraw it every vsync, which
  // held the sheet's own animation to about 30 frames a second.
  MO.calmed = false;
  MO.calm = function(on) {
    MO.calmed = !!on;
    var fx = MO.fx;
    if (fx && fx.layer) fx.layer.classList.toggle('absorb-mo-calm', MO.calmed);
  };
  MO.fx = MO.fx || null;

  // Upstream's own look: the sentence coloured, nothing of this script's.
  MO.plain = function() {
    return !MO.hlOk || MO.eink || (MO.hlStyle === 'classic' && !MO.wordMode);
  };

  var wordDimOpacity = '''
    '$forkReadAlongDimOpacity'
    r''';

  function wordRgb(color) {
    var hex = /^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(color || '');
    if (hex) return hex.slice(1).map(function(c) { return parseInt(c, 16); });
    var rgb = /rgba?\(([-\d.]+)[, ]+([-\d.]+)[, ]+([-\d.]+)/.exec(color || '');
    return rgb ? rgb.slice(1).map(Number) : null;
  }

  function wordHeardRgb(fx) {
    var accent = wordRgb(MO.color);
    if (!accent || !fx || !fx.inkRgb || fx.blend !== 'multiply') return accent;
    return accent.map(function(c, i) { return c * 0.55 + fx.inkRgb[i] * 0.45; });
  }

  // The highlight colour at [alpha], as rgba().
  MO.rgba = function(alpha) {
    var rgb = wordRgb(MO.color);
    return rgb ? 'rgba(' + rgb.join(', ') + ', ' + alpha + ')' : MO.color;
  };

  // Text colours only: the sentence (Classic, and Ink Trail by sentence),
  // and what has been heard (Ink Trail by word). Shapes are drawn on the layer.
  MO.css = function() {
    if (MO.plain() || (MO.fx && MO.fx.vertical)) return wbase.css();
    var s = MO.hlStyle, w = MO.wordMode;
    var ease = 'cubic-bezier(0.16, 1, 0.3, 1)';
    // The mark slides at a constant speed. Android shows about 30 of the web
    // view's frames a second, and the eased curve did most of the move within
    // 50 ms, in one or two of them: a jump and a settle, not a slide.
    var slide = 'linear';
    // Each shape group must blend with the book, so the layer itself
    // cannot establish a stacking context.
    var css = '#absorb-mo-fx { position: absolute; left: 0; top: 0; width: 0; height: 0;' +
      ' pointer-events: none; }' +
      ' #absorb-mo-fx > div { position: absolute; left: 0; top: 0; z-index: 2147483000; }' +
      // Only the pill and glow move as a whole. A group of its own layer
      // is one more blended surface the size of the page.
      ' #absorb-mo-fx > .absorb-mo-pill, #absorb-mo-fx > .absorb-mo-glow { will-change: transform; }' +
      ' #absorb-mo-fx .absorb-mo-g { transition: opacity 240ms ' + ease + '; }' +
      ' #absorb-mo-fx .absorb-mo-g > div { position: absolute; left: 0; top: 0; }' +
      ' #absorb-mo-fx .absorb-mo-g.absorb-mo-out { opacity: 0 !important; transition-duration: 280ms; }' +
      ' #absorb-mo-fx .absorb-mo-pill, #absorb-mo-fx .absorb-mo-glow { opacity: 0;' +
      ' transition: transform 200ms ' + slide + ', width 200ms ' + slide + ', height 200ms ' + slide +
      ', opacity 220ms ' + ease + '; }' +
      ' #absorb-mo-fx .absorb-mo-glow { transition-duration: 320ms; }' +
      ' @media (prefers-reduced-motion: reduce) { #absorb-mo-fx .absorb-mo-pill,' +
      ' #absorb-mo-fx .absorb-mo-glow { transition: opacity 160ms linear; } }' +
      ' #absorb-mo-fx.absorb-mo-calm .absorb-mo-pill, #absorb-mo-fx.absorb-mo-calm .absorb-mo-glow,' +
      ' #absorb-mo-fx.absorb-mo-calm .absorb-mo-g { transition: none !important; }';
    if (s === 'classic' || (s === 'ink' && !w)) css += wbase.css();
    if (s === 'ink' && w) {
      var rgb = wordHeardRgb(MO.fx);
      var heard = rgb ? 'rgb(' + rgb.map(Math.round).join(', ') + ')' : MO.color;
      css += ' ::highlight(absorb-mo-heard) { color: ' + heard + '; }';
    }
    return css;
  };

  MO.restyle = function() {
    var vs = MO.views();
    for (var i = 0; i < vs.length; i++) {
      var doc = vs[i].contents && vs[i].contents.document;
      if (doc && doc.getElementById('absorbNarrationStyle')) MO.style(doc);
    }
  };

  function wordClearDim(fx) {
    var docs = fx.dimDocs || [];
    for (var i = 0; i < docs.length; i++) {
      try { docs[i].defaultView.CSS.highlights.delete('absorb-mo-dim'); } catch (e) {}
    }
    fx.dimDocs = [];
  }

  function wordDisposeFx(fx) {
    if (!fx) return;
    if (fx.previous) wordDisposeFx(fx.previous);
    if (fx.raf) fx.win.cancelAnimationFrame(fx.raf);
    if (fx.layer) {
      [fx.pill, fx.glow].forEach(function(el) {
        if (el && el.absorbSnapFrame) fx.win.cancelAnimationFrame(el.absorbSnapFrame);
      });
      fx.layer.remove();
    }
    if (fx.fadeRaf) fx.win.cancelAnimationFrame(fx.fadeRaf);
    wordClearDim(fx);
    for (var i = 0; i < MO.hlNames.length; i++) {
      try { fx.win.CSS.highlights.delete(MO.hlNames[i]); } catch (e) {}
    }
  }

  // Everything this script painted goes, at once.
  MO.fxReset = function() {
    var fx = MO.fx;
    MO.fx = null;
    wordDisposeFx(fx);
  };

  // Upstream's show clears the old sentence itself before lighting the
  // next; only a clear from outside (read along stopping) takes the layer.
  MO.clear = function() {
    wbase.clear();
    if (!MO.inShow) MO.fxReset();
  };

  MO.setMode = function(style, word) {
    if (MO.hlStyles.indexOf(style) < 0) style = 'classic';
    word = !!word && MO.hlOk && !MO.eink;
    if (style === MO.hlStyle && word === MO.wordMode) return;
    MO.hlStyle = style;
    MO.wordMode = word;
    MO.fxReset();
    MO.restyle();
  };

  // The lit sentence as a range: upstream's element, or the timing index
  // script's highlighted range. Null for one it had to wrap in spans.
  MO.curRange = function() {
    var c = MO.cur;
    if (!c) return null;
    try {
      if (c.key) return c.win && c.el && c.el.range ? c.el.range : null;
      if (!c.isConnected) return null;
      var r = c.ownerDocument.createRange();
      r.selectNodeContents(c);
      return r;
    } catch (e) { return null; }
  };

  // The text of [r] as pieces of text nodes, in reading order.
  MO.pieces = function(r) {
    var out = [], root = r.commonAncestorContainer;
    var add = function(n) {
      if (n.parentElement && n.parentElement.closest('rt, script, style')) return;
      var a = n === r.startContainer ? r.startOffset : 0;
      var b = n === r.endContainer ? r.endOffset : n.nodeValue.length;
      if (b > a) out.push({ n: n, a: a, b: b });
    };
    if (root.nodeType === 3) { add(root); return out; }
    var doc = root.ownerDocument || root;
    var tw = doc.createTreeWalker(root, 4, null, false), n;
    while ((n = tw.nextNode())) {
      if (r.intersectsNode(n)) add(n);
    }
    return out;
  };

  // The character [k] of the pieces' text: its piece and offset.
  MO.charAt = function(ps, k) {
    var seen = 0;
    for (var i = 0; i < ps.length; i++) {
      var len = ps[i].b - ps[i].a;
      if (k < seen + len) return { p: i, o: ps[i].a + (k - seen) };
      seen += len;
    }
    var last = ps.length - 1;
    return { p: last, o: ps[last].b };
  };

  // Offsets are UTF-16 in both Segmenter and DOM ranges, even when a
  // single word spans several inline nodes.
  function wordSegments(text, doc) {
    if (!window.Intl || !Intl.Segmenter) return null;
    var lang = doc.documentElement.lang || doc.documentElement.getAttribute('xml:lang');
    var segmenter;
    try {
      segmenter = new Intl.Segmenter(lang || undefined, { granularity: 'word' });
    } catch (e) {
      segmenter = new Intl.Segmenter(undefined, { granularity: 'word' });
    }
    return Array.from(segmenter.segment(text)).filter(function(s) { return s.isWordLike; });
  }

  MO.wordIn = function(fx, frac) {
    var ps = fx.ps, text = fx.text;
    if (fx.lastNonSpace < 0) return null;
    var at = Math.min(fx.lastNonSpace, Math.max(0, Math.ceil(text.length * frac) - 1));
    var a, b;
    if (fx.segments) {
      var words = fx.segments, lo = 0, hi = words.length;
      if (!hi) return null;
      while (lo < hi) {
        var mid = (lo + hi) >> 1, seg = words[mid];
        if (seg.index + seg.segment.length <= at) lo = mid + 1;
        else hi = mid;
      }
      var word = words[Math.min(lo, words.length - 1)];
      a = word.index;
      b = a + word.segment.length;
    } else {
      while (/\s/.test(text.charAt(at))) at++;
      a = at;
      b = at + 1;
      while (a > 0 && !/\s/.test(text.charAt(a - 1))) a--;
      while (b < text.length && !/\s/.test(text.charAt(b))) b++;
    }
    var start = MO.charAt(ps, a), end = MO.charAt(ps, b - 1);
    return { q: start.p, so: start.o, p: end.p, o: end.o + 1 };
  };

  function wordRects(r, pieces, referenceRects) {
    var rects = [], doc = r.startContainer.ownerDocument;
    for (var i = 0; i < pieces.length; i++) {
      var p = pieces[i];
      if (!r.intersectsNode(p.n)) continue;
      var a = p.n === r.startContainer ? r.startOffset : p.a;
      var b = p.n === r.endContainer ? r.endOffset : p.b;
      if (b <= a) continue;
      var boxes = MO.fxSpan(doc, p.n, a, p.n, b).getClientRects();
      // A short sentence and a footnote can supply just two rects. The
      // footnote still has geometry, but should not set the drop cap cutoff.
      var referenceRun = referenceRects && !(p.n.parentElement && p.n.parentElement.closest('sup, sub'));
      for (var j = 0; j < boxes.length; j++) {
        var box = boxes[j];
        if (box.width < 0.5 || box.height < 0.5) continue;
        rects.push(box);
        if (referenceRun) referenceRects.push(box);
      }
    }
    return rects;
  }

  function wordMedianHeight(rects) {
    var heights = rects.map(function(r) { return r.height; });
    heights.sort(function(a, b) { return a - b; });
    return heights.length ? heights[(heights.length - 1) >> 1] : Infinity;
  }

  // Join text on the same line, leaving out drop caps that span several
  // lines. A subset of the sentence needs the full sentence's reference.
  MO.lines = function(r, win, reference, pieces, rects) {
    var referenceRects = reference ? null : [];
    rects = rects || wordRects(r, pieces || MO.pieces(r), referenceRects);
    var out = [], sx = win.scrollX || 0, sy = win.scrollY || 0;
    var tall = (reference || wordMedianHeight(referenceRects.length ? referenceRects : rects)) * 1.6;
    for (var i = 0; i < rects.length; i++) {
      var b = rects[i];
      if (b.height > tall) continue;
      var mid = (b.top + b.bottom) / 2, hit = null;
      for (var j = 0; j < out.length; j++) {
        var line = out[j], lineHeight = line.b - line.t;
        if (Math.abs(line.mid - mid) < Math.max(3, b.height * 0.3) &&
            b.left + sx <= line.r + lineHeight && b.right + sx >= line.l - lineHeight) {
          hit = line;
          break;
        }
      }
      if (hit) {
        hit.l = Math.min(hit.l, b.left + sx); hit.r = Math.max(hit.r, b.right + sx);
        hit.t = Math.min(hit.t, b.top + sy); hit.b = Math.max(hit.b, b.bottom + sy);
      } else {
        out.push({ l: b.left + sx, r: b.right + sx, t: b.top + sy, b: b.bottom + sy, mid: mid });
      }
    }
    return out;
  };

  // Match the shapes to the page's current ink, sampled at the audio tick.
  MO.fxBlend = function(fx, ink) {
    if (ink === fx.ink) return;
    fx.ink = ink;
    var rgb = fx.inkRgb = wordRgb(ink);
    var luminance = rgb ? [0.2126, 0.7152, 0.0722].reduce(function(sum, weight, i) {
      var c = rgb[i] / 255;
      return sum + weight * (c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4));
    }, 0) : 0;
    fx.blend = luminance < 0.5 ? 'multiply' : 'screen';
    fx.recolor = true;
  };

  MO.fxSpan = function(doc, n0, o0, n1, o1) {
    var x = doc.createRange();
    x.setStart(n0, o0);
    x.setEnd(n1, o1);
    return x;
  };

  // Lays [boxes] into the children of [g], as many as needed.
  MO.boxes = function(g, boxes, paint) {
    var doc = g.ownerDocument;
    while (g.children.length < boxes.length) g.appendChild(doc.createElement('div'));
    while (g.children.length > boxes.length) g.removeChild(g.lastChild);
    for (var i = 0; i < boxes.length; i++) {
      var el = g.children[i], b = boxes[i];
      el.style.transform = 'translate(' + b.x.toFixed(1) + 'px, ' + b.y.toFixed(1) + 'px)';
      el.style.width = Math.max(0, b.w).toFixed(1) + 'px';
      el.style.height = Math.max(0, b.h).toFixed(1) + 'px';
      paint(el, i);
    }
  };

  // Snap a hidden shape into place. Restore its transition once the new
  // position has had a chance to paint, without forcing layout.
  MO.place = function(el, x, y, w, h) {
    if (el.style.opacity !== '1') {
      el.style.transition = 'none';
      var win = el.ownerDocument.defaultView;
      if (el.absorbSnapFrame) win.cancelAnimationFrame(el.absorbSnapFrame);
      el.absorbSnapFrame = win.requestAnimationFrame(function() {
        el.absorbSnapFrame = win.requestAnimationFrame(function() {
          el.absorbSnapFrame = 0;
          el.style.transition = '';
        });
      });
    }
    el.style.transform = 'translate(' + x.toFixed(1) + 'px, ' + y.toFixed(1) + 'px)';
    el.style.width = Math.max(0, w).toFixed(1) + 'px';
    el.style.height = Math.max(0, h).toFixed(1) + 'px';
  };

  // Prepare the sentence and read its layout. Layer changes wait until
  // paint has measured the current word or letter too.
  MO.fxFor = function(r) {
    var doc = r.startContainer.ownerDocument || r.startContainer;
    var win = doc.defaultView;
    if (!win || !win.CSS || !win.CSS.highlights || !doc.body) return null;
    var fx = MO.fx, bodyStyle = win.getComputedStyle(doc.body);
    var key = [r.startContainer, r.startOffset, r.endContainer, r.endOffset];
    var same = fx && fx.doc === doc && fx.key && (!fx.layer || fx.layer.isConnected) &&
      fx.key.every(function(value, i) { return value === key[i]; });
    var textEl = r.startContainer.nodeType === 1 ? r.startContainer : r.startContainer.parentElement;
    var textStyle = textEl && textEl !== doc.body ? win.getComputedStyle(textEl) : bodyStyle;
    var vertical = (bodyStyle.writingMode || '').indexOf('vertical') === 0 ||
      (textStyle.writingMode || '').indexOf('vertical') === 0;
    if (!fx || fx.doc !== doc || fx.vertical !== vertical || (fx.layer && !fx.layer.isConnected)) {
      fx = MO.fx = { doc: doc, win: win, vertical: vertical, previous: fx, raf: 0, fadeRaf: 0 };
      same = false;
    }
    MO.fxBlend(fx, bodyStyle.color);
    if (fx.color !== MO.color) {
      fx.color = MO.color;
      fx.recolor = true;
    }
    if (!same) {
      fx.oldRange = fx.r;
      fx.key = key;
      fx.r = r;
      fx.fresh = true;
      if (vertical) return fx;
      fx.ps = MO.pieces(r);
      fx.text = fx.ps.map(function(p) { return p.n.nodeValue.slice(p.a, p.b); }).join('');
      fx.lastNonSpace = fx.text.trimEnd().length - 1;
      fx.segments = MO.wordMode && /^(classic|glide|lamp)$/.test(MO.hlStyle)
        ? wordSegments(fx.text, doc) : null;
      fx.rtl = textStyle.direction === 'rtl';
      fx.fontSize = textStyle.fontSize;
      fx.markerPad = Math.max(2, (parseFloat(fx.fontSize) || 16) * 0.2);
      if (MO.hlStyle !== 'ink') {
        var referenceRects = [], rects = wordRects(r, fx.ps, referenceRects);
        fx.reference = wordMedianHeight(referenceRects.length ? referenceRects : rects);
        fx.allLines = MO.lines(r, win, fx.reference, fx.ps, rects);
      }
      fx.shown = -1;
      fx.last = '';
    } else if (!vertical && MO.hlStyle !== 'ink') {
      // A font change or a page turn can reflow the same sentence.
      fx.remeasure = true;
    }
    return fx;
  };

  function wordLayer(fx) {
    var doc = fx.doc;
    if (!fx.layer) {
      var layer = fx.layer = doc.createElement('div');
      layer.id = 'absorb-mo-fx';
      if (MO.calmed) layer.classList.add('absorb-mo-calm');
      layer.setAttribute('aria-hidden', 'true');
      fx.pill = doc.createElement('div');
      fx.pill.className = 'absorb-mo-pill';
      fx.glow = doc.createElement('div');
      fx.glow.className = 'absorb-mo-glow';
      layer.appendChild(fx.glow);
      layer.appendChild(fx.pill);
      doc.documentElement.appendChild(layer);
    }
    if (fx.g) {
      var old = fx.g;
      old.className = 'absorb-mo-g absorb-mo-out';
      // Timers in the book's frame can stall on Android WebView. Fading
      // groups left behind pile up as blended layers until the page runs
      // out of tile memory and stops drawing parts of itself, so each new
      // sentence drops the earlier ones, and the timer runs out here.
      fx.layer.querySelectorAll('.absorb-mo-out').forEach(function(el) {
        if (el !== old) el.remove();
      });
      setTimeout(function() { old.remove(); }, 320);
    }
    fx.g = doc.createElement('div');
    fx.g.className = 'absorb-mo-g';
    if (MO.hlStyle === 'marker') fx.g.style.fontSize = fx.fontSize;
    fx.layer.insertBefore(fx.g, fx.glow);
  }

  // Read the ink in adjacent views only when the lit sentence changes.
  function wordDimTargets(fx) {
    var docs = new Set(MO.views().map(function(view) {
      return view.contents && view.contents.document;
    }));
    docs.add(fx.doc);
    var targets = [];
    docs.forEach(function(doc) {
      try {
        var win = doc && doc.defaultView;
        if (!win || !win.Highlight || !win.CSS || !win.CSS.highlights || !doc.body) return;
        var style = doc === fx.doc ? null : win.getComputedStyle(doc.body);
        if (style && (style.writingMode || '').indexOf('vertical') === 0) return;
        var ink = style ? wordRgb(style.color) : fx.inkRgb;
        targets.push({ doc: doc, ink: ink || [0, 0, 0] });
      } catch (e) {}
    });
    return targets;
  }

  function wordDimViews(fx, targets) {
    wordClearDim(fx);
    targets.forEach(function(target) {
      var doc = target.doc, win = doc.defaultView, body = doc.body, r = fx.r;
      try {
        var ranges = doc === fx.doc ? [
          MO.fxSpan(doc, body, 0, r.startContainer, r.startOffset),
          MO.fxSpan(doc, r.endContainer, r.endOffset, body, body.childNodes.length)
        ] : [MO.fxSpan(doc, body, 0, body, body.childNodes.length)];
        var st = doc.getElementById('absorbNarrationDim');
        if (!st) {
          st = doc.createElement('style');
          st.id = 'absorbNarrationDim';
          (doc.head || doc.documentElement).appendChild(st);
        }
        var dim = 'rgba(' + target.ink.join(', ') + ', ' + wordDimOpacity + ')';
        st.textContent = '::highlight(absorb-mo-dim) { color: ' + dim + '; }';
        win.CSS.highlights.set('absorb-mo-dim', new win.Highlight(...ranges));
        fx.dimDocs.push(doc);
      } catch (e) {}
    });
  }

  // Colours [old] from the highlight colour back to the page's text colour.
  MO.inkFade = function(fx, old) {
    var doc = fx.doc, win = fx.win;
    var from = wordHeardRgb(fx), to = fx.inkRgb;
    if (!from || !to || MO.reduce) return;
    if (fx.fadeRaf) win.cancelAnimationFrame(fx.fadeRaf);
    var st = doc.getElementById('absorbNarrationFade');
    if (!st) {
      st = doc.createElement('style');
      st.id = 'absorbNarrationFade';
      (doc.head || doc.documentElement).appendChild(st);
    }
    try { win.CSS.highlights.set('absorb-mo-fade', new win.Highlight(old.cloneRange())); } catch (e) { return; }
    // Rewriting the sheet each frame reparses it and restyles the whole
    // chapter; one rule's colour, set only when it changes, does not.
    st.textContent = '::highlight(absorb-mo-fade) { }';
    var rule = st.sheet && st.sheet.cssRules[0];
    var shown = '';
    var start = win.performance.now();
    var step = function() {
      var t = Math.min(1, (win.performance.now() - start) / 420);
      var e = 1 - Math.pow(1 - t, 3);
      var c = [0, 1, 2].map(function(i) { return Math.round(from[i] + (to[i] - from[i]) * e); });
      var colour = 'rgb(' + c.join(', ') + ')';
      if (colour !== shown) {
        shown = colour;
        if (rule) rule.style.color = colour;
        else st.textContent = '::highlight(absorb-mo-fade) { color: ' + colour + '; }';
      }
      fx.fadeRaf = t < 1 ? win.requestAnimationFrame(step) : 0;
      if (t === 1) { win.CSS.highlights.delete('absorb-mo-fade'); st.textContent = ''; }
    };
    step();
  };

  function wordSameBox(a, b) {
    return a === b || !!(a && b && a.l === b.l && a.r === b.r && a.t === b.t && a.b === b.b);
  }

  // Paints the style at [f] of the way through the sentence (-1: by
  // sentence). Only what changed is touched.
  MO.paint = function(fx, f) {
    var s = MO.hlStyle, doc = fx.doc, win = fx.win, r = fx.r, ps = fx.ps;
    var reg = win.CSS.highlights, blend = fx.blend;
    var byWord = f >= 0 && fx.text.length > 0;
    var stroke = s === 'marker' || s === 'pen';
    var word = byWord && !stroke && s !== 'ink' ? MO.wordIn(fx, f) : null;
    var cut = null, heard = null;
    var sig = word ? word.q + ':' + word.so + ':' + word.p + ':' + word.o : '-';
    if (byWord && (stroke || s === 'ink')) {
      var at = Math.min(fx.text.length - 1e-6, f * fx.text.length), k = Math.floor(at);
      cut = MO.charAt(ps, k);
      sig = cut.p + ':' + cut.o;
      if (stroke) sig += ':' + (at - k).toFixed(3);
    }
    var unchanged = sig === fx.last && !fx.fresh && !fx.recolor;
    if (unchanged && (!fx.remeasure || s === 'ink')) return;

    var oldLines = fx.allLines;
    if (fx.remeasure && s !== 'ink') fx.allLines = MO.lines(r, win, fx.reference, ps);
    fx.remeasure = false;
    var all = fx.allLines, rtl = fx.rtl;
    var sameCutLine = function(line) {
      var c = cut.line, h = c.b - c.t;
      return Math.abs((c.t + c.b - line.t - line.b) / 2) < Math.max(4, h * 0.3) &&
        c.l <= line.r + h && c.r >= line.l - h;
    };
    if (cut && stroke) {
      var p = ps[cut.p];
      heard = MO.lines(MO.fxSpan(doc, r.startContainer, r.startOffset, p.n, cut.o), win, fx.reference, ps);
      cut.line = MO.lines(MO.fxSpan(doc, p.n, cut.o, p.n, cut.o + 1), win, fx.reference, [p])[0];
      if (cut.line) {
        var c = cut.line, progress = at - k;
        cut.x = rtl ? c.r - progress * (c.r - c.l) : c.l + progress * (c.r - c.l);
        var line = heard.find(sameCutLine);
        if (line) {
          if (rtl) line.l = Math.min(line.l, cut.x);
          else line.r = Math.max(line.r, cut.x);
        } else {
          heard.push({ l: rtl ? cut.x : c.l, r: rtl ? c.r : cut.x, t: c.t, b: c.b });
        }
      }
    }
    var wordBox = word ? MO.lines(MO.fxSpan(doc, ps[word.q].n, word.so, ps[word.p].n, word.o),
      win, fx.reference, ps.slice(word.q, word.p + 1))[0] || null : null;
    if (unchanged && !stroke && wordSameBox(fx.wordBox, wordBox) &&
        oldLines.length === all.length && all.every(function(line, i) { return wordSameBox(line, oldLines[i]); })) return;
    fx.wordBox = wordBox;
    var dimTargets = s === 'lamp' && fx.fresh ? wordDimTargets(fx) : null;

    // All geometry reads above operate on the same layout.
    wordDisposeFx(fx.previous);
    fx.previous = null;
    if (fx.fresh || fx.recolor) MO.style(doc);
    if (dimTargets) wordDimViews(fx, dimTargets);
    if (fx.fresh) {
      if (fx.oldRange && s === 'ink' && MO.wordMode) MO.inkFade(fx, fx.oldRange);
      fx.oldRange = null;
      wordLayer(fx);
    }
    fx.last = sig;
    fx.recolor = false;
    var band = function(ls, padX, padY) {
      var out = [];
      for (var i = 0; i < ls.length; i++) {
        out.push({ x: ls[i].l - padX, y: ls[i].t - padY, w: ls[i].r - ls[i].l + padX * 2, h: ls[i].b - ls[i].t + padY * 2 });
      }
      return out;
    };
    var under = function(ls, thick) {
      var out = [];
      for (var i = 0; i < ls.length; i++) {
        out.push({ x: ls[i].l, y: ls[i].b - 1, w: ls[i].r - ls[i].l, h: thick });
      }
      return out;
    };
    var g = fx.g, pill = fx.pill, glow = fx.glow;
    if (s === 'glide' || s === 'marker' || s === 'lamp') g.style.mixBlendMode = blend;
    var setShape = function(el, color, radius) {
      el.style.background = color;
      el.style.borderRadius = radius;
    };
    var lampLight = function(strength) {
      return 'radial-gradient(closest-side, ' + MO.rgba(strength) + ', ' +
        MO.rgba(strength * 0.5) + ' 55%, ' + MO.rgba(0) + ')';
    };
    switch (s) {
      case 'glide':
        MO.boxes(g, band(all, 3, 1), function(el) { setShape(el, MO.rgba(0.13), '6px'); });
        break;
      case 'marker':
        MO.boxes(g, band(byWord ? heard : all, fx.markerPad, 2), function(el) {
          el.style.background = MO.rgba(0.34);
          el.style.clipPath = 'polygon(min(0.25em, 40%) 0, 100% 0, ' +
            'calc(100% - min(0.25em, 40%)) 100%, 0 100%)';
        });
        break;
      case 'pen':
        var solid = under(byWord ? heard : all, 2.5);
        var rest = [];
        if (byWord && cut.line) {
          var tail = all.find(sameCutLine);
          if (tail) {
            var left = rtl ? tail.l : cut.x + 3;
            var right = rtl ? cut.x - 3 : tail.r;
            if (right > left) rest.push({ x: left, y: tail.b - 0.5, w: right - left, h: 1.5 });
          }
        }
        MO.boxes(g, solid.concat(rest), function(el, i) {
          if (i < solid.length) {
            setShape(el, MO.color, '2px');
            el.style.backgroundImage = '';
          } else {
            el.style.background = 'transparent';
            el.style.backgroundImage = 'radial-gradient(circle, ' + MO.rgba(0.35) + ' 0.75px, transparent 0.9px)';
            el.style.backgroundSize = '5px 1.5px';
            el.style.backgroundPosition = rtl ? 'right top' : 'left top';
            el.style.borderRadius = '';
          }
        });
        break;
      case 'lamp':
        MO.boxes(g, band(all, 4, 1), function(el) {
          setShape(el, MO.rgba(0.17), '6px');
        });
        break;
      default:
        MO.boxes(g, [], function() {});
    }
    // The word pill: Glide and Classic by word.
    if ((s === 'glide' || s === 'classic') && wordBox) {
      MO.place(pill, wordBox.l - 4, wordBox.t - 2, wordBox.r - wordBox.l + 8, wordBox.b - wordBox.t + 4);
      pill.style.background = MO.rgba(s === 'glide' ? 0.3 : 0.24);
      pill.style.borderRadius = '7px';
      pill.style.boxShadow = s === 'glide' ? 'inset 0 0 0 1px ' + MO.rgba(0.45) : 'none';
      pill.style.mixBlendMode = blend;
      pill.style.opacity = '1';
    } else {
      pill.style.opacity = '0';
    }
    // The glow: Lamplight by word.
    if (s === 'lamp' && wordBox) {
      var h = wordBox.b - wordBox.t, size = Math.max(h * 3.2, (wordBox.r - wordBox.l) * 1.6);
      var cx = (wordBox.l + wordBox.r) / 2, cy = (wordBox.t + wordBox.b) / 2;
      MO.place(glow, cx - size / 2, cy - h * 0.8, size, h * 1.6);
      glow.style.borderRadius = '50%';
      glow.style.background = lampLight(0.45);
      glow.style.mixBlendMode = blend;
      glow.style.opacity = '1';
    } else {
      glow.style.opacity = '0';
    }
    // Text colour.
    if (s === 'ink' && byWord) {
      var hr = new win.Highlight(MO.fxSpan(doc, r.startContainer, r.startOffset, ps[cut.p].n, Math.min(cut.o + 1, ps[cut.p].b)));
      reg.set('absorb-mo-heard', hr);
    } else {
      reg.delete('absorb-mo-heard');
    }
    fx.fresh = false;
  };

  // Where the voice is now: the last tick's place moved on by its rate,
  // never further than a little past the next tick, never back within one
  // sentence.
  MO.now = function(fx, now) {
    var b = fx.base;
    if (!b || b.f < 0) return -1;
    var f = b.f;
    var timed = b.timed ? MO.timedAt(fx, b, now) : null;
    if (timed != null) {
      f = Math.min(1, timed);
    } else if (b.rate > 0) {
      var dt = Math.min(now - b.t, wordInterpolationMs) / 1000;
      f = Math.min(1, b.f + b.rate * dt);
    }
    if (fx.shown >= 0 && f < fx.shown && fx.shown - f < 0.08) f = fx.shown;
    fx.shown = f;
    return f;
  };

  MO.frame = function() {
    var fx = MO.fx;
    if (!fx) return;
    fx.raf = 0;
    var now = fx.win.performance.now();
    try {
      if (fx.layer && !fx.layer.isConnected) return;
      MO.paint(fx, MO.now(fx, now));
    } catch (e) { return; }
    if (fx.base && fx.base.rate > 0 && fx.base.f >= 0 && !MO.reduce && now - fx.base.t < wordInterpolationMs) {
      fx.raf = fx.win.requestAnimationFrame(MO.frame);
    }
  };

  // Paints the lit sentence in the style, the voice [frac] of the way through
  // its text (-1: by sentence), moving on by [rate] a second.
  MO.fill = function(frac, rate) {
    if (MO.plain()) { MO.fxReset(); return; }
    var r = MO.curRange();
    if (!r) { MO.fxReset(); return; }
    try {
      var fx = MO.fxFor(r);
      if (!fx) { MO.fxReset(); return; }
      if (fx.vertical) {
        wordDisposeFx(fx.previous);
        fx.previous = null;
        if (fx.fresh || fx.recolor) MO.style(fx.doc);
        fx.fresh = fx.recolor = false;
        return;
      }
      fx.base = { f: MO.wordMode ? frac : -1, rate: rate > 0 ? rate : 0, t: fx.win.performance.now() };
      var pend = MO.pendingTimed;
      if (pend && fx.base.f >= 0) { fx.base.timed = pend.words; fx.base.run = pend.run; }
      if (fx.raf) { fx.win.cancelAnimationFrame(fx.raf); fx.raf = 0; }
      MO.frame();
    } catch (e) {
      MO.fxReset();
    }
  };

  // Word element [wid] in the lit sentence's text: its first character, the
  // character after it, and the text's length. Null when it isn't inside.
  MO.wordSpan = function(fx, wid) {
    var el = fx.doc.getElementById(wid);
    if (!el || !fx.ps || !fx.text || !fx.text.length) return null;
    var seen = 0, a = -1, b = -1;
    for (var i = 0; i < fx.ps.length; i++) {
      var p = fx.ps[i], len = p.b - p.a;
      if (el === p.n || el.contains(p.n)) {
        if (a < 0) a = seen;
        b = seen + len;
      } else if (a >= 0) {
        break;
      }
      seen += len;
    }
    return a < 0 || b <= a ? null : { a: a, b: b, n: fx.text.length };
  };

  // A word-level read along: MO.showWords with the mark on the word its own
  // timing says, [words] being [id, start, end] in seconds from now. While
  // [run], the page moves the mark on by itself until the next tick.
  MO.showTimed = function(href, id, words, rate, frac, style) {
    MO.setMode(style || 'classic', true);
    MO.inShow = true;
    var w;
    try { w = MO.show(href, id); } finally { MO.inShow = false; }
    MO.pendingTimed = words && words.length ? { words: words, run: rate > 0 } : null;
    try { MO.fill(frac, rate); } finally { MO.pendingTimed = null; }
    return w;
  };

  // Where the timed words put the voice at [now], as a share of the text;
  // null when the page can't place the word.
  MO.timedAt = function(fx, b, now) {
    var at = (b.run ? Math.min(now - b.t, wordInterpolationMs) : 0) / 1000 + timedLead;
    var ws = b.timed, k = 0;
    while (k + 1 < ws.length && at >= ws[k + 1][1]) k++;
    var wd = ws[k], span = wd[2] - wd[1];
    var p = span > 0 ? Math.max(0, Math.min(1, (at - wd[1]) / span)) : 1;
    var cache = fx.ps && (fx.ps.timedSpans || (fx.ps.timedSpans = {}));
    if (!cache) return null;
    if (!(wd[0] in cache)) cache[wd[0]] = MO.wordSpan(fx, wd[0]);
    var s = cache[wd[0]];
    if (!s) return null;
    // Half a character back from the mark's end, so MO.wordIn's ceil lands
    // inside this word, never on the next one by a rounding error.
    return (s.a + Math.max(1, (s.b - s.a) * p) - 0.5) / s.n;
  };

  // MO.show in highlight [style], marking the voice when [frac] is 0 or more.
  MO.showWords = function(href, id, frac, style, rate) {
    MO.setMode(style || 'classic', frac >= 0);
    MO.inShow = true;
    var w;
    try { w = MO.show(href, id); } finally { MO.inShow = false; }
    MO.fill(frac, rate || 0);
    return w;
  };
''';
