// Fork-owned: the page side of text to speech, installed as
// `window.__absorbTTS`. It cuts the section in view into sentences and keeps
// a DOM Range for each. The sentence and word being read are painted by read
// along's own script (`__absorbMO`, see narration_words.dart), so its style,
// motion, colour and word or sentence setting are the ones read along uses;
// the CSS Custom Highlight API keeps the book's markup (and with it every
// CFI) untouched. Where the mark is gets answered the way upstream's
// narration script answers it ('on', 'low', 'before', 'after',
// 'far-before', 'far-after', 'missing'), so the reader follows it the same
// way. See FORK_NOTES.md.

import 'dart:convert';

import '../read_along_script.dart' show cssHex;
import 'narration_words.dart';

String forkTtsBootstrap(int argb, {bool eink = false}) =>
    '(function() {'
    'var T = window.__absorbTTS = window.__absorbTTS || {};'
    "T.color = '${cssHex(argb)}';"
    'T.eink = ${eink ? 'true' : 'false'};'
    '$_body'
    '})();';

/// Lights sentence [i] with the voice on letters [a] to [b] of it, in read
/// along [style], by word when the style or [byWord] says so, the mark moving
/// on by [pace] of the sentence a second until the next call. [calm]: a sheet
/// or the menu is up, so the mark jumps instead of sliding.
String forkTtsShowSource(
  int i,
  int a,
  int b, {
  required String style,
  required bool byWord,
  double pace = 0,
  bool calm = false,
}) {
  final word = ForkReadAlongStyle.followsWords(style, byWord);
  final rate = word && pace > 0 ? pace : 0.0;
  return '${forkNarrationCalmSource(calm)}; window.__absorbTTS ? '
      '__absorbTTS.show($i, $a, $b, ${jsonEncode(style)}, $word, ${rate.toStringAsFixed(5)}) : ""';
}

const String _body = r'''
  T.list = T.list || null;
  T.href = T.href || '';
  T.doc = T.doc || null;

  T.views = function() {
    try { return rendition.manager.views.all() || []; } catch (e) { return []; }
  };

  T.same = function(a, b) {
    a = (a || '').split('#')[0];
    b = (b || '').split('#')[0];
    if (!a || !b) return false;
    if (a === b) return true;
    if (a.length > b.length) return a.slice(-b.length - 1) === '/' + b;
    return b.slice(-a.length - 1) === '/' + a;
  };

  T.viewFor = function(href) {
    var vs = T.views();
    for (var i = 0; i < vs.length; i++) {
      if (vs[i].section && T.same(vs[i].section.href, href) && vs[i].contents) return vs[i];
    }
    return null;
  };

  T.BLOCK = /^(p|div|li|h[1-6]|blockquote|pre|td|th|dt|dd|figcaption|section|article|aside|header|footer|tr|table|ul|ol|dl|figure|body|hr)$/i;
  T.SKIP = /^(script|style|noscript|rt|rp|svg|math|template|head|title)$/i;
  T.WORDY = /[0-9A-Za-z\u00C0-\u024F\u0370-\u03FF\u0400-\u04FF\u0590-\u06FF\u0900-\u097F\u3040-\u30FF\u3400-\u9FFF\uAC00-\uD7AF]/;

  T.ABBR = /(?:^|[\s(])(?:Mr|Mrs|Ms|Mx|Dr|St|Jr|Sr|Prof|Mt|Capt|Col|Gen|Lt|Sgt|Rev|Hon|vs|etc|No|e\.g|i\.e)\.\s*$/i;

  // What is not read aloud: page numbers, footnote markers, and anything
  // hidden. Each element is judged once per section.
  T.NOISE = /(^|\s)(pagebreak|noteref|annoref)(\s|$)/;
  T.unheard = function(e) {
    var seen = T.heard || (T.heard = new WeakMap());
    if (seen.has(e)) return seen.get(e);
    var no = false;
    try {
      var type = (e.getAttribute('epub:type') || '') + ' ' + (e.getAttribute('role') || '').replace('doc-', '');
      no = T.NOISE.test(type) || e.hidden || e.getAttribute('aria-hidden') === 'true';
      if (!no) {
        var cs = e.ownerDocument.defaultView.getComputedStyle(e);
        no = cs.display === 'none' || cs.visibility === 'hidden';
      }
    } catch (x) {}
    seen.set(e, no);
    return no;
  };

  T.blockOf = function(n) {
    var e = n.parentNode;
    while (e && e.nodeType === 1 && !T.BLOCK.test(e.tagName)) e = e.parentNode;
    return e;
  };

  T.split = function(text, lang) {
    var out = [];
    try {
      if (window.Intl && Intl.Segmenter) {
        var seg = new Intl.Segmenter(lang || undefined, { granularity: 'sentence' });
        var it = seg.segment(text)[Symbol.iterator](), s;
        while (!(s = it.next()).done) out.push([s.value.index, s.value.index + s.value.segment.length]);
        return out;
      }
    } catch (e) {}
    var re = /[^.!?\u2026\u3002]+(?:[.!?\u2026\u3002]+["'\u201D\u2019)\]]*\s*|$)/g, m;
    while ((m = re.exec(text)) !== null) {
      if (!m[0].length) { re.lastIndex++; continue; }
      out.push([m.index, m.index + m[0].length]);
    }
    return out;
  };

  // Long runs with no full stop are cut at a space, so no one utterance is
  // more than an engine takes.
  T.cap = function(text, a, b, out) {
    while (b - a > 600) {
      var cut = text.lastIndexOf(' ', a + 600);
      if (cut <= a) cut = a + 600;
      out.push([a, cut]);
      a = cut;
    }
    out.push([a, b]);
  };

  // Every sentence of [doc] in reading order: its text, and the text nodes
  // it is drawn from with the letters where each starts.
  T.segment = function(doc) {
    var body = doc.body;
    if (!body) return [];
    var lang = '';
    try { lang = doc.documentElement.lang || doc.documentElement.getAttribute('xml:lang') || ''; } catch (e) {}
    var tw = doc.createTreeWalker(body, NodeFilter.SHOW_TEXT, {
      acceptNode: function(n) {
        for (var e = n.parentNode; e && e !== body; e = e.parentNode) {
          if (e.nodeType === 1 && (T.SKIP.test(e.tagName) || T.unheard(e))) return NodeFilter.FILTER_REJECT;
        }
        return NodeFilter.FILTER_ACCEPT;
      }
    }, false);
    var out = [], block = null, pieces = [], text = '', n;
    function flush() {
      if (!pieces.length) return;
      var spans = [], parts = T.split(text, lang), joined = [];
      // "Dr." and the like don't end a sentence, whatever the splitter says.
      for (var q = 0; q < parts.length; q++) {
        var last = joined[joined.length - 1];
        if (last && T.ABBR.test(text.slice(last[0], last[1]))) last[1] = parts[q][1];
        else joined.push([parts[q][0], parts[q][1]]);
      }
      parts = joined;
      for (var i = 0; i < parts.length; i++) T.cap(text, parts[i][0], parts[i][1], spans);
      for (var j = 0; j < spans.length; j++) {
        var a = spans[j][0], b = spans[j][1];
        while (a < b && /\s/.test(text.charAt(a))) a++;
        while (b > a && /\s/.test(text.charAt(b - 1))) b--;
        var t = text.slice(a, b);
        if (!T.WORDY.test(t)) continue;
        out.push({ text: t.replace(/\s+/g, ' '), raw: t, a: a, b: b, pieces: pieces });
      }
      pieces = [];
      text = '';
    }
    while (n = tw.nextNode()) {
      var bl = T.blockOf(n);
      if (bl !== block) { flush(); block = bl; }
      pieces.push({ node: n, at: text.length });
      text += n.textContent;
    }
    flush();
    return out;
  };

  // A spot in a sentence's text, as a node and offset in the page.
  T.point = function(s, pos) {
    var ps = s.pieces, at = s.a + pos, k = 0;
    for (var i = 0; i < ps.length; i++) {
      if (ps[i].at <= at) k = i; else break;
    }
    var len = ps[k].node.textContent.length;
    return [ps[k].node, Math.max(0, Math.min(len, at - ps[k].at))];
  };

  // Letters [x, y) of sentence [s]'s text. The spoken text has its runs of
  // space folded to one, so letters are counted back into the page's own.
  T.raw = function(s, x) {
    if (s.raw.length === s.text.length) return x;
    var i = 0, j = 0;
    while (j < x && i < s.raw.length) {
      if (/\s/.test(s.raw.charAt(i))) {
        while (i + 1 < s.raw.length && /\s/.test(s.raw.charAt(i + 1))) i++;
      }
      i++;
      j++;
    }
    return i;
  };

  T.range = function(i, x, y) {
    var s = T.list && T.list[i];
    if (!s || !T.doc) return null;
    if (x == null || x < 0) { x = 0; y = s.text.length; }
    var p = T.point(s, T.raw(s, x)), q = T.point(s, T.raw(s, Math.max(x, y)));
    try {
      var r = T.doc.createRange();
      r.setStart(p[0], p[1]);
      r.setEnd(q[0], q[1]);
      return r;
    } catch (e) { return null; }
  };

  T.alive = function() {
    try {
      return !!(T.doc && T.doc.defaultView && T.doc.defaultView.frameElement &&
        T.doc.defaultView.frameElement.isConnected && T.viewFor(T.href));
    } catch (e) { return false; }
  };

  T.visibleRect = function(doc, rect) {
    var out = { v: true, dir: 0 };
    try {
      if (!rect || (rect.width === 0 && rect.height === 0)) return out;
      var fe = doc.defaultView.frameElement;
      var fr = fe ? fe.getBoundingClientRect() : { left: 0, top: 0 };
      var flow = '';
      try { flow = (rendition.settings && rendition.settings.flow) || ''; } catch (e0) {}
      if (flow.indexOf('scrolled') === -1) {
        var x = fr.left + (rect.left + rect.right) / 2;
        out.v = x >= 0 && x < window.innerWidth;
        out.dir = x < 0 ? -1 : (x >= window.innerWidth ? 1 : 0);
        out.far = x < -window.innerWidth || x >= window.innerWidth * 2;
      } else {
        var y = fr.top + (rect.top + rect.bottom) / 2;
        out.v = y >= 0 && y < window.innerHeight;
        out.dir = y < 0 ? -1 : (y >= window.innerHeight ? 1 : 0);
        out.low = out.v && y > window.innerHeight * 0.7;
        out.far = y < -window.innerHeight || y >= window.innerHeight * 2;
      }
    } catch (e) {}
    return out;
  };

  T.firstRect = function(r) {
    if (!r) return null;
    var rs = r.getClientRects();
    for (var i = 0; i < rs.length; i++) if (rs[i].width > 0 || rs[i].height > 0) return rs[i];
    return r.getBoundingClientRect();
  };

  // Written only when the colour or e-ink changes: a new stylesheet makes
  // the whole section's style be worked out again.
  T.style = function(doc) {
    try {
      var st = doc.getElementById('absorbTtsStyle');
      if (!st) {
        st = doc.createElement('style');
        st.id = 'absorbTtsStyle';
        (doc.head || doc.documentElement).appendChild(st);
      }
      var c = T.color, key = c + (T.eink ? '|e' : '');
      if (st.getAttribute('data-k') === key) return;
      st.setAttribute('data-k', key);
      st.textContent = T.eink
        ? '::highlight(absorb-tts) { text-decoration: underline; text-decoration-thickness: 2px; text-underline-offset: 3px; }' +
          '::highlight(absorb-tts-w) { text-decoration: underline; text-decoration-thickness: 3px; text-underline-offset: 3px; }'
        : '::highlight(absorb-tts) { color: ' + c + '; }' +
          '::highlight(absorb-tts-w) { color: ' + c + '; background-color: ' + c + '33; }';
    } catch (e) {}
  };

  T.setColor = function(hex) {
    T.color = hex;
    if (T.doc) T.style(T.doc);
  };

  // Without the Highlight API (an older WebView), the sentence is lit with
  // the reader's own highlight layer, which leaves the text alone too.
  T.overlay = function(sr) {
    var cfi = '';
    try {
      var v = T.viewFor(T.href);
      if (sr && v) cfi = v.contents.cfiFromRange(sr);
    } catch (e) {}
    if (cfi === T.lit) return;
    try { if (T.lit) rendition.annotations.remove(T.lit, 'highlight'); } catch (e) {}
    T.lit = cfi;
    if (!cfi) return;
    try {
      rendition.annotations.add('highlight', cfi, {}, null, 'absorb-tts-hl',
        { fill: T.color, 'fill-opacity': '0.3', 'mix-blend-mode': 'multiply' });
    } catch (e) {}
  };

  T.paint = function(sr, wr) {
    try {
      var w = T.doc.defaultView;
      if (!w.CSS || !w.CSS.highlights || !w.Highlight) return T.overlay(sr);
      T.style(T.doc);
      if (sr) w.CSS.highlights.set('absorb-tts', new w.Highlight(sr));
      else w.CSS.highlights.delete('absorb-tts');
      if (wr) w.CSS.highlights.set('absorb-tts-w', new w.Highlight(wr));
      else w.CSS.highlights.delete('absorb-tts-w');
    } catch (e) {}
  };

  // Read along's painter, handed sentence [i] as the one it has lit: it
  // draws it in [style] with the mark on [wr] when [word], moving on by
  // [rate] of the sentence a second. False when its script isn't in the page
  // or the page has no Highlight API, and the sentence is painted here.
  T.mo = function(i, sr, wr, style, word, rate) {
    var MO = window.__absorbMO, w = T.doc.defaultView;
    if (!MO || !MO.fill || !MO.setMode || !MO.unlight) return false;
    if (!w.CSS || !w.CSS.highlights || !w.Highlight) return false;
    MO.setMode(style || 'classic', !!word);
    var key = 'tts:' + T.href + '#' + i, c = MO.cur;
    if (!c || c.key !== key || c.win !== w) {
      // As read along's own show does: the old sentence goes, the shapes
      // stay to move on to the new one.
      MO.inShow = true;
      try { MO.unlight(); } finally { MO.inShow = false; }
      MO.style(T.doc);
      w.CSS.highlights.set('absorb-mo', new w.Highlight(sr));
      MO.cur = { key: key, tts: true, win: w, node: sr.startContainer, el: {
        range: sr, ownerDocument: T.doc,
        getClientRects: function() { return sr.getClientRects(); },
        getBoundingClientRect: function() { return sr.getBoundingClientRect(); }
      } };
    }
    var f = -1;
    if (word && wr) {
      // The word's first letter, as a share of the sentence's text.
      var pre = T.doc.createRange(), r = MO.cur.el.range;
      pre.setStart(r.startContainer, r.startOffset);
      pre.setEnd(wr.startContainer, wr.startOffset);
      var n = r.toString().length;
      if (n) f = Math.min(1, (pre.toString().length + 0.5) / n);
    }
    MO.fill(f, f >= 0 ? rate : 0);
    return true;
  };

  T.clear = function() {
    var MO = window.__absorbMO;
    if (MO && MO.cur && MO.cur.tts) MO.clear();
    T.overlay(null);
    var vs = T.views();
    for (var i = 0; i < vs.length; i++) {
      try {
        var w = vs[i].contents.document.defaultView;
        w.CSS.highlights.delete('absorb-tts');
        w.CSS.highlights.delete('absorb-tts-w');
      } catch (e) {}
    }
  };

  T.answer = function(start) {
    T.markI = -1;
    var texts = [];
    for (var i = 0; i < T.list.length; i++) texts.push(T.list[i].text);
    return JSON.stringify({ href: T.href, texts: texts, start: start });
  };

  T.take = function(v) {
    T.clear();
    T.heard = null;
    T.href = v.section.href;
    T.doc = v.contents.document;
    T.list = T.segment(T.doc);
  };

  // Where reading starts: the sentence holding [cfi] (a selection), or the
  // first one whose end is on the page in view.
  // The loaded section [cfi] is in, with its range there. With the next or
  // the last section loaded beside it, a CFI's path can fit both, so the
  // section it names is the one taken, as read along's idsAt does.
  T.viewAt = function(cfi) {
    var spine = -1;
    try { spine = new ePub.CFI(cfi).spinePos; } catch (e) {}
    var vs = T.views();
    for (var i = 0; i < vs.length; i++) {
      var v = vs[i];
      if (!v.section || (spine >= 0 && v.section.index !== spine)) continue;
      var r = null;
      try { r = v.contents.range(cfi); } catch (e) {}
      if (r) return { v: v, r: r };
    }
    return null;
  };

  T.load = function(cfi) {
    var vs = T.views();
    if (cfi) {
      var at = T.viewAt(cfi);
      if (at) {
        var r = at.r;
        T.take(at.v);
        for (var j = 0; j < T.list.length; j++) {
          var end = T.range(j, T.list[j].text.length - 1, T.list[j].text.length);
          if (end && r.comparePoint(end.startContainer, end.startOffset) >= 0) return T.answer(j);
        }
        return T.answer(Math.max(0, T.list.length - 1));
      }
      return '';
    }
    for (var k = 0; k < vs.length; k++) {
      var v = vs[k];
      if (!v.section || !v.contents || !v.contents.document) continue;
      T.heard = null;
      var doc = v.contents.document, list = T.segment(doc);
      var was = { list: T.list, doc: T.doc, href: T.href };
      T.list = list; T.doc = doc; T.href = v.section.href;
      for (var m = 0; m < list.length; m++) {
        var tail = T.range(m, list[m].text.length - 1, list[m].text.length);
        var vis = T.visibleRect(doc, T.firstRect(tail));
        // A page with no sentence ending on it (a picture, a title) starts
        // at the first one after it.
        if (vis.v || vis.dir > 0) { T.clear(); return T.answer(m); }
      }
      T.list = was.list; T.doc = was.doc; T.href = was.href;
    }
    return '';
  };

  // The section [href] read from its start, once it is on screen.
  T.loadSection = function(href) {
    var v = T.viewFor(href);
    if (!v) return '';
    T.take(v);
    return T.answer(0);
  };

  // After the page was laid out again: the same sentences, fresh ranges.
  T.reload = function() {
    var v = T.viewFor(T.href);
    if (!v) return false;
    T.heard = null;
    T.doc = v.contents.document;
    T.list = T.segment(T.doc);
    return true;
  };

  T.show = function(i, x, y, style, word, rate) {
    if (!T.alive()) return 'missing';
    var sr = T.range(i, -1, -1);
    if (!sr) return 'missing';
    // Kept so the way back works once the reader has browsed into another
    // section and this one's ranges are gone.
    if (T.markI !== i) { T.markI = i; T.markCfi = T.cfi(i); }
    // The word places the page even when only the sentence is lit, so a
    // sentence running onto the next page turns it as the voice gets there.
    var wr = (x != null && x >= 0) ? T.range(i, x, y) : null;
    if (!T.mo(i, sr, wr, style, word, rate)) T.paint(sr, word ? wr : null);
    var vis = T.visibleRect(T.doc, T.firstRect(wr || sr));
    if (vis.low) return 'low';
    if (vis.far) return vis.dir < 0 ? 'far-before' : 'far-after';
    return vis.v ? 'on' : (vis.dir < 0 ? 'before' : 'after');
  };

  T.cfi = function(i) {
    var v = T.viewFor(T.href), r = T.range(i, 0, 1);
    if (!v || !r) return '';
    try { return v.contents.cfiFromRange(r); } catch (e) { return ''; }
  };

  T.go = function(i) {
    var c = T.cfi(i) || (i === T.markI ? T.markCfi : '');
    if (!c && !T.href) return false;
    try { rendition.display(c || T.href); return true; } catch (e) { return false; }
  };

  T.reveal = function(i, x, y) {
    var c = null;
    try { c = rendition.manager && rendition.manager.container; } catch (e0) {}
    var r = (x != null && x >= 0) ? T.range(i, x, y) : T.range(i, -1, -1);
    var rect = T.firstRect(r);
    if (!rect || !c) return false;
    try {
      var fe = T.doc.defaultView.frameElement;
      var fr = fe ? fe.getBoundingClientRect() : { top: 0 };
      c.scrollTo({ top: c.scrollTop + fr.top + rect.top - window.innerHeight * 0.25, behavior: 'smooth' });
      return true;
    } catch (e) { return false; }
  };

  // The section after this one, shown; its href, or '' at the end.
  T.next = function() {
    var items = [];
    try { items = book.spine.spineItems || []; } catch (e) {}
    var at = -1;
    for (var i = 0; i < items.length; i++) if (T.same(items[i].href, T.href)) { at = i; break; }
    for (var j = at + 1; j > 0 && j < items.length; j++) {
      if (items[j].linear === false || items[j].linear === 'no') continue;
      try { rendition.display(items[j].href); } catch (e) {}
      return items[j].href;
    }
    return '';
  };
''';
