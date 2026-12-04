// Fork-owned: the reader page's side of story guide links. Names are marked
// with the CSS Custom Highlight API, so the book's own DOM is never changed
// and positions (CFIs) stay the same as on every other device. A press that
// lands on a marked name is kept; the reader asks for it with `claim()` when
// the tap reaches it, so the page never turns under a link. A web view
// without the API shows no links. See FORK_NOTES.md.
library;

import 'dart:convert';

import 'guide_links.dart';

/// Installs `window.absorbGuideLinks` once per page and hands it [names] and
/// the look. [color] is `#rrggbb`. [every] marks every mention, else the
/// first of each name on each page (each screen in scroll mode). A name with
/// key '' is matched, so it hides shorter names inside it, but never marked.
/// The string's value when evaluated is false when the web view has no CSS
/// Custom Highlight API (no links can show), else true.
String forkGuideLinksCall({
  required bool on,
  required String mark,
  required bool every,
  required String color,
  required List<GuideLinkName> names,
}) {
  final payload = jsonEncode({
    'on': on,
    'mark': mark,
    'every': every,
    'color': color,
    'names': [
      for (final n in names) [n.text, n.key],
    ],
  });
  return '$_install\n(function () { try { return window.absorbGuideLinks.set($payload); } catch (e) { return null; } })();';
}

const _install = r'''
(function () {
  if (window.absorbGuideLinks) return;
  var G = (window.absorbGuideLinks = { opts: null, re: null, keys: {}, sig: null });

  function esc(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }
  function can(w) { return !!(w && w.CSS && w.CSS.highlights && w.Highlight); }
  function contents() {
    try { return rendition.getContents() || []; } catch (e) { return []; }
  }
  function scrolled() {
    return document.body.classList.contains('absorb-scrolled');
  }

  // What each chapter document last showed. Ranges are kept until the names
  // change or the body changes (read along splits and joins text nodes), and
  // pages are grouped again only when the layout changes, so a page turn
  // with nothing new does no work.
  function state(doc) {
    return doc.__absorbGl || (doc.__absorbGl = {
      dirty: true, names: null, items: null, shown: [], byNode: null,
      layout: null, look: null, on: false,
    });
  }

  function style(doc) {
    var o = G.opts;
    var el = doc.getElementById('absorb-gl-style');
    if (!el) {
      el = doc.createElement('style');
      el.id = 'absorb-gl-style';
      (doc.head || doc.documentElement).appendChild(el);
    }
    var c = o.color;
    el.textContent = o.mark === 'tint'
      ? '::highlight(absorb-gl){background-color:' + c + '33;}'
      : '::highlight(absorb-gl){color:' + c + ';text-decoration:underline;' +
        'text-decoration-color:' + c + 'a0;text-decoration-thickness:1px;' +
        'text-underline-offset:3px;}';
  }

  // Every linked match in the chapter. A name with key '' only blocks
  // shorter names inside it.
  function scan(doc) {
    var out = [];
    var root = doc.body;
    if (!root || !G.re) return out;
    var walker = doc.createTreeWalker(root, NodeFilter.SHOW_TEXT, null, false);
    var node;
    while ((node = walker.nextNode())) {
      var parent = node.parentElement;
      if (parent && parent.closest('script, style, rt')) continue;
      var text = (node.nodeValue || '').replace(/’/g, "'");
      if (text.length < 3) continue;
      G.re.lastIndex = 0;
      var m;
      while ((m = G.re.exec(text))) {
        var k = G.keys[m[0]];
        if (!k) continue;
        var r = doc.createRange();
        r.setStart(node, m.index);
        r.setEnd(node, m.index + m[0].length);
        out.push({ r: r, k: k, n: node, s: m.index, e: m.index + m[0].length });
      }
    }
    return out;
  }

  // Changes when the chapter is laid out again (size, font, mode).
  function layoutOf(doc, w) {
    var m = rendition.manager;
    var de = doc.documentElement || {};
    var b = doc.body || {};
    var s = scrolled();
    return [
      s ? 1 : 0, de.scrollWidth, de.scrollHeight, b.scrollWidth, b.scrollHeight,
      (m && m.layout && m.layout.delta) || 0, w.innerWidth, w.innerHeight,
      s && m && m.container ? m.container.clientHeight : 0,
    ].join(',');
  }

  // The page a range sits on: columns across in paginated mode, screens down
  // in scroll mode. Laid out once per layout, so marks never move on a turn.
  function pageOf(r, w) {
    var rects = r.getClientRects();
    if (!rects.length) return -1;
    var m = rendition.manager;
    if (scrolled()) {
      var h = (m && m.container && m.container.clientHeight) || w.innerHeight || 1;
      return Math.floor((rects[0].top + (w.scrollY || 0)) / h);
    }
    var delta = (m && m.layout && m.layout.delta) || w.innerWidth || 1;
    return Math.floor((rects[0].left + (w.scrollX || 0)) / delta);
  }

  function firsts(items, w) {
    var seen = {};
    return items.filter(function (i) {
      var id = i.k + '@' + pageOf(i.r, w);
      if (seen[id]) return false;
      seen[id] = true;
      return true;
    });
  }

  function byNode(items) {
    var map = new Map();
    items.forEach(function (i) {
      var list = map.get(i.n);
      if (!list) map.set(i.n, (list = []));
      list.push(i);
    });
    return map;
  }

  function paint(c) {
    var doc = c && c.document;
    var w = c && c.window;
    if (!doc || !can(w)) return;
    var st = state(doc);
    var o = G.opts;
    if (!o || !o.on || !G.re) {
      if (st.on) w.CSS.highlights.delete('absorb-gl');
      st.on = false;
      st.shown = [];
      st.byNode = null;
      return;
    }
    var look = o.mark + '|' + o.color;
    if (st.look !== look) {
      style(doc);
      st.look = look;
    }
    var fresh = false;
    if (st.dirty || st.names !== G.sig || !st.items) {
      st.dirty = false;
      st.names = G.sig;
      st.items = scan(doc);
      fresh = true;
    }
    var layout = o.every ? 'every' : layoutOf(doc, w);
    if (!fresh && st.on && st.layout === layout) return;
    st.layout = layout;
    st.shown = o.every ? st.items : firsts(st.items, w);
    st.byNode = byNode(st.shown);
    var h = new w.Highlight();
    st.shown.forEach(function (i) { h.add(i.r); });
    w.CSS.highlights.set('absorb-gl', h);
    st.on = true;
  }

  function near(r, x, y) {
    var rects = r.getClientRects();
    for (var j = 0; j < rects.length; j++) {
      var b = rects[j];
      if (x >= b.left - 2 && x <= b.right + 2 && y >= b.top - 2 && y <= b.bottom + 2) {
        return true;
      }
    }
    return false;
  }

  // The marked name under a press. The caret under it names the text node,
  // so only the marks in that node are measured; ranges kept from before
  // the body changed are all measured.
  function hitAt(doc, x, y) {
    var st = doc.__absorbGl;
    if (!st || !st.on) return null;
    var list = st.shown;
    if (st.byNode && !st.dirty && doc.caretRangeFromPoint) {
      var cr = null;
      try { cr = doc.caretRangeFromPoint(x, y); } catch (e) {}
      if (cr) {
        var at = st.byNode.get(cr.startContainer) || [];
        var under = at.filter(function (i) {
          return cr.startOffset >= i.s && cr.startOffset <= i.e;
        });
        for (var u = 0; u < under.length; u++) {
          if (near(under[u].r, x, y)) return under[u];
        }
      }
    }
    // The caret can land beside the mark (a word's edge, another node):
    // then every shown mark is measured.
    for (var i = 0; i < list.length; i++) {
      if (near(list[i].r, x, y)) return list[i];
    }
    return null;
  }

  function watch(doc, w) {
    var MO = w && w.MutationObserver;
    if (!MO || !doc.body) return;
    // Only changes to the book's text count: the style above sits in head.
    new MO(function (records) {
      var st = doc.__absorbGl;
      if (!st || st.dirty) return;
      for (var i = 0; i < records.length; i++) {
        var t = records[i].target;
        var el = t && (t.nodeType === 1 ? t : t.parentElement);
        if (el && el.closest && el.closest('head, style')) continue;
        st.dirty = true;
        return;
      }
    }).observe(doc.body, { childList: true, subtree: true, characterData: true });
  }

  function attach(c) {
    var doc = c && c.document;
    if (!doc || doc.__absorbGlTap) return;
    doc.__absorbGlTap = true;
    state(doc);
    watch(doc, c.window);
    var sx = 0, sy = 0, st0 = 0;
    doc.addEventListener('pointerdown', function (e) {
      sx = e.clientX; sy = e.clientY; st0 = e.timeStamp;
      var hit = G.opts && G.opts.on ? hitAt(doc, e.clientX, e.clientY) : null;
      G.pressed = hit ? { k: hit.k, at: Date.now() } : null;
    }, true);
    // A press that became a drag or a long press (selecting) is no tap. Held
    // time comes from the events' own stamps: a busy page runs handlers late.
    doc.addEventListener('pointerup', function (e) {
      var p = G.pressed;
      if (!p) return;
      if (e.timeStamp - st0 > 450 || Math.abs(e.clientX - sx) > 10 || Math.abs(e.clientY - sy) > 10) {
        G.pressed = null;
      }
    }, true);
    doc.addEventListener('pointercancel', function () { G.pressed = null; }, true);
  }

  // The link the last tap pressed, once; null when it pressed none.
  G.claim = function () {
    var p = G.pressed;
    G.pressed = null;
    if (!p || Date.now() - p.at > 1500) return null;
    var sel = null;
    contents().forEach(function (c) {
      var s = c.window && c.window.getSelection && c.window.getSelection();
      if (s && String(s).length > 0) sel = s;
    });
    return sel ? null : p.k;
  };

  G.paintAll = function () { contents().forEach(paint); };

  // Takes the names and look; true when this web view can show links.
  G.set = function (o) {
    var sig = JSON.stringify(o.names);
    if (sig !== G.sig) {
      G.sig = sig;
      G.keys = {};
      o.names.forEach(function (n) { G.keys[n[0]] = n[1]; });
      G.re = o.names.length
        ? new RegExp('(?<![\\p{L}\\p{N}])(?:' + o.names.map(function (n) { return esc(n[0]); }).join('|') + ')(?![\\p{L}\\p{N}])', 'gu')
        : null;
    }
    G.opts = o;
    G.paintAll();
    return can(window);
  };

  try {
    rendition.hooks.content.register(function (c) { attach(c); paint(c); });
    rendition.on('relocated', function () { G.paintAll(); });
  } catch (e) {}
  contents().forEach(attach);
})();
''';
