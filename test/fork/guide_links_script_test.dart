import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/guide_links.dart';
import 'package:absorb/services/fork/guide_links_script.dart';
import 'package:flutter_test/flutter_test.dart';

// Runs the story guide links page script under node against a small stand-in
// for a chapter's DOM and the reader's rendition, counting the work it does:
// text scans (tree walks) and measurements (getClientRects).
const _harness = r'''
const fs = require('fs');
const vm = require('vm');
const calls = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));

function env(opts) {
  opts = opts || {};
  const count = { walks: 0, rects: 0 };
  let clock = 1000000;
  // Text nodes laid out on one line, 10px a letter, each after the last.
  let x = 0;
  function el(tag, kids) {
    const e = { nodeType: 1, tagName: tag.toUpperCase(), childNodes: [], parentElement: null,
      closest(sel) {
        const tags = sel.split(',').map((s) => s.trim().toUpperCase());
        for (let n = this; n; n = n.parentElement) if (tags.includes(n.tagName)) return n;
        return null;
      } };
    for (const k of kids || []) { k.parentElement = e; e.childNodes.push(k); }
    return e;
  }
  function text(t) { const n = { nodeType: 3, nodeValue: t, base: x }; x += t.length * 10 + 10; return n; }
  const nodes = [
    text('The White House stood near the House of Anna.'),
    text('Anna met Anna again by the House.'),
  ];
  const body = el('body', [el('p', [nodes[0]]), el('p', [nodes[1]])]);
  const head = el('head', []);
  const listeners = {};
  let observer = null;
  const doc = {
    body, head, documentElement: { scrollWidth: 2000, scrollHeight: 800 },
    getElementById(id) { return head.childNodes.find((n) => n.id === id) || null; },
    createElement(tag) { return el(tag, []); },
    createTreeWalker(root) {
      count.walks++;
      const order = [];
      (function walk(n) { for (const k of n.childNodes) { if (k.nodeType === 3) order.push(k); else walk(k); } })(root);
      let i = -1;
      return { nextNode() { return ++i < order.length ? order[i] : null; } };
    },
    createRange() {
      return { setStart(n, o) { this.n = n; this.s = o; }, setEnd(n, o) { this.e = o; },
        getClientRects() {
          count.rects++;
          return [{ left: this.n.base + this.s * 10, right: this.n.base + this.e * 10, top: 0, bottom: 20 }];
        } };
    },
    caretRangeFromPoint(px) {
      const n = nodes.find((t) => px >= t.base && px <= t.base + t.nodeValue.length * 10);
      return n ? { startContainer: n, startOffset: Math.round((px - n.base) / 10) } : null;
    },
    addEventListener(type, fn) { listeners[type] = fn; },
  };
  head.appendChild = (n) => { n.parentElement = head; head.childNodes.push(n); };
  class Highlight { constructor() { this.ranges = []; } add(r) { this.ranges.push(r); } }
  const win = {
    innerWidth: 1000, innerHeight: 800, scrollX: 0, scrollY: 0,
    CSS: { highlights: new Map() }, Highlight,
    MutationObserver: class { constructor(fn) { observer = fn; } observe() {} },
    getSelection: () => ({ toString: () => opts.selection || '' }),
  };
  const content = { document: doc, window: win };
  const hooks = [], relocated = [];
  const rendition = {
    getContents: () => [content],
    hooks: { content: { register: (f) => hooks.push(f) } },
    on: (e, f) => { if (e === 'relocated') relocated.push(f); },
    manager: { layout: { delta: 300 } },
  };
  const ctx = {
    rendition, NodeFilter: { SHOW_TEXT: 4 }, Map, JSON, RegExp, Math, String,
    document: { body: { classList: { contains: () => false } } },
    Date: { now: () => clock },
  };
  if (!opts.noApi) { ctx.CSS = { highlights: new Map() }; ctx.Highlight = Highlight; }
  ctx.window = ctx;
  vm.createContext(ctx);
  return {
    count, doc, win, nodes, head,
    run: (name) => vm.runInContext(calls[name], ctx),
    load: () => hooks.forEach((f) => f(content)),
    turn: () => relocated.forEach((f) => f()),
    mutate: (target) => observer([{ target }]),
    tick: (ms) => { clock += ms; },
    press: (px, type) => listeners[type || 'pointerdown']({ clientX: px, clientY: 10, timeStamp: clock }),
    claim: () => vm.runInContext('absorbGuideLinks.claim()', ctx),
    shown: () => {
      const h = win.CSS.highlights.get('absorb-gl');
      return h ? h.ranges.map((r) => r.n.nodeValue.slice(r.s, r.e) + '@' + nodes.indexOf(r.n) + ':' + r.s) : [];
    },
    style: () => (head.childNodes[0] || {}).textContent || '',
  };
}

const out = {};

// Repeat set and a turn with nothing changed: no scan, no measuring.
{
  const e = env();
  out.supported = e.run('first');
  e.load();
  const after = { ...e.count };
  out.repeatSet = e.run('first');
  e.turn(); e.turn();
  out.idle = { before: after, after: { ...e.count } };
  out.firstShown = e.shown();
  // The look alone restyles; nothing is scanned or measured.
  e.run('tint');
  out.tint = { count: { ...e.count }, style: e.style() };
  // Every mention: no new scan, no measuring.
  e.run('every');
  out.every = { count: { ...e.count }, shown: e.shown() };
  // A change in the style sheet is not the book changing.
  e.mutate(e.head.childNodes[0]);
  e.turn();
  out.headMutation = { ...e.count };
  // Read along changing the text: the next turn scans again.
  e.mutate(e.nodes[1]);
  e.turn();
  out.bodyMutation = { ...e.count };
  e.turn();
  out.afterRescan = { ...e.count };
  // A layout change groups pages again without a scan.
  e.run('first');
  const before = { ...e.count };
  e.doc.documentElement.scrollWidth = 3000;
  e.turn();
  out.relayout = { before, after: { ...e.count } };
}

// Presses and claim.
{
  const e = env();
  e.run('every');
  e.load();
  const annaAt = e.nodes[1].base + 15; // inside the first "Anna" of node 1
  let rects = e.count.rects;
  e.press(annaAt);
  out.pressRects = e.count.rects - rects;
  e.press(annaAt, 'pointerup');
  out.claim1 = e.claim();
  out.claim2 = e.claim();
  e.press(annaAt); e.tick(2000);
  out.expired = e.claim();
  e.press(annaAt); e.press(annaAt, 'pointercancel');
  out.cancelled = e.claim();
  e.press(e.nodes[0].base + 45); // "White House", blocked
  out.blocked = e.claim();
  e.press(annaAt); e.tick(600); e.press(annaAt, 'pointerup');
  out.longPress = e.claim();
}

// A selection open: the press is no link tap.
{
  const e = env({ selection: 'Anna' });
  e.run('every'); e.load();
  e.press(e.nodes[1].base + 15);
  out.withSelection = e.claim();
}

// No Highlight API: set says so.
{
  const e = env({ noApi: true });
  out.unsupported = e.run('first');
}

console.log(JSON.stringify(out));
''';

String _call({String mark = 'underline', bool every = false}) =>
    forkGuideLinksCall(
      on: true,
      mark: mark,
      every: every,
      color: '#112233',
      names: const <GuideLinkName>[
        (text: 'White House', key: ''),
        (text: 'House', key: 'house'),
        (text: 'Anna', key: 'anna'),
      ],
    );

void main() {
  final node = Process.runSync('which', ['node']).exitCode == 0;
  late Map<String, dynamic> out;

  setUpAll(() async {
    if (!node) return;
    final dir = await Directory.systemTemp.createTemp('guide-links-js-');
    addTearDown(() => dir.delete(recursive: true));
    final harness = File('${dir.path}/harness.js')..writeAsStringSync(_harness);
    final calls = File('${dir.path}/calls.json')
      ..writeAsStringSync(
        jsonEncode({
          'first': _call(),
          'tint': _call(mark: 'tint'),
          'every': _call(every: true),
        }),
      );
    final result = await Process.run('node', [harness.path, calls.path]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    out = jsonDecode(result.stdout as String) as Map<String, dynamic>;
  });

  final skip = node ? false : 'node is not installed';

  test('set says whether the Highlight API is there', () {
    expect(out['supported'], isTrue);
    expect(out['repeatSet'], isTrue);
    expect(out['unsupported'], isFalse);
  }, skip: skip);

  test('a repeat set or a turn with nothing changed does no work', () {
    final idle = out['idle'] as Map;
    expect(idle['before']['walks'], 1);
    expect(idle['after'], idle['before']);
  }, skip: skip);

  test('marks the first mention per page and never a blocked name', () {
    // Pages are 300px wide, 10px a letter. "House" inside "White House" is
    // never marked; the later "Anna"s share page 1 with the first one.
    expect(out['firstShown'], ['House@0:31', 'Anna@0:40', 'House@1:27']);
    final every = out['every'] as Map;
    expect(every['shown'], [
      'House@0:31',
      'Anna@0:40',
      'Anna@1:0',
      'Anna@1:9',
      'House@1:27',
    ]);
  }, skip: skip);

  test('a look or every change restyles without scanning', () {
    final idle = out['idle']['after'] as Map;
    final tint = out['tint'] as Map;
    expect(tint['count'], idle);
    expect(tint['style'], contains('background-color:#11223333'));
    final every = out['every']['count'] as Map;
    expect(every, idle);
  }, skip: skip);

  test('only a change to the body scans again', () {
    final every = out['every']['count'] as Map;
    expect(out['headMutation'], every);
    expect(out['bodyMutation']['walks'], every['walks'] + 1);
    expect(out['afterRescan'], out['bodyMutation']);
    final relayout = out['relayout'] as Map;
    expect(relayout['after']['walks'], relayout['before']['walks']);
    expect(
      relayout['after']['rects'],
      greaterThan(relayout['before']['rects']),
    );
  }, skip: skip);

  test('claim gives the pressed link once, and not after expiry or cancel', () {
    expect(out['pressRects'], 1);
    expect(out['claim1'], 'anna');
    expect(out['claim2'], isNull);
    expect(out['expired'], isNull);
    expect(out['cancelled'], isNull);
    expect(out['blocked'], isNull);
    expect(out['longPress'], isNull);
    expect(out['withSelection'], isNull);
  }, skip: skip);
}
