import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/tts_page_script.dart';
import 'package:flutter_test/flutter_test.dart';

// Runs the text to speech page script under node against a small stand-in
// for a section's DOM, so what gets read aloud is checked by what the script
// does: the sentences it cuts, what it leaves out, and how a spoken letter
// maps back to the page's own text.
const _harness = r'''
const fs = require('fs');
const vm = require('vm');

function el(tag, attrs, kids, style) {
  const e = { nodeType: 1, tagName: tag.toUpperCase(), attrs: attrs || {}, style: style || {},
    childNodes: [], hidden: !!(attrs && attrs.hidden),
    getAttribute(k) { return k in this.attrs ? this.attrs[k] : null; } };
  for (const k of kids || []) { k.parentNode = e; e.childNodes.push(k); }
  return e;
}
function text(t) { return { nodeType: 3, textContent: t }; }

const body = el('body', {}, [
  el('p', {}, [text('Dr. Hale waited at the far end. The  rain   had stopped.')]),
  el('p', {}, [text('Before the break'), el('span', { 'epub:type': 'pagebreak' }, [text('12')]),
    text(' and after it.'), el('a', { 'epub:type': 'noteref' }, [text('3')])]),
  el('p', {}, [text('Nobody hears this.')], { display: 'none' }),
  el('p', { 'aria-hidden': 'true' }, [text('Nor this.')]),
  el('h2', {}, [text('Chapter Two')]),
  el('p', {}, [text('word '.repeat(200).trim())]),
]);
const win = { getComputedStyle: (e) => ({ display: e.style.display || 'block', visibility: 'visible' }) };
function setOwner(n) { n.ownerDocument = doc; for (const k of n.childNodes || []) setOwner(k); }
const doc = {
  body, defaultView: win, documentElement: { lang: 'en', getAttribute() { return null; } },
  createTreeWalker(root, what, filter) {
    const order = [];
    (function walk(n) {
      for (const k of n.childNodes) {
        if (k.nodeType === 3) order.push(k); else walk(k);
      }
    })(root);
    let i = -1;
    return { nextNode() {
      while (++i < order.length) {
        if (filter.acceptNode(order[i]) === 1) return order[i];
      }
      return null;
    } };
  },
};
setOwner(body);

const ctx = { NodeFilter: { SHOW_TEXT: 4, FILTER_ACCEPT: 1, FILTER_REJECT: 2 }, Intl, WeakMap, Symbol };
ctx.window = ctx;
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(process.argv[2], 'utf8'), ctx);
const T = ctx.__absorbTTS;
const list = T.segment(doc);
const first = list[0];
console.log(JSON.stringify({
  texts: list.map((s) => s.text),
  // "had" in the spoken text of the second sentence, mapped to the page.
  rawHad: (() => { const s = list[1]; const x = s.text.indexOf('had'); return s.raw.slice(T.raw(s, x), T.raw(s, x + 3)); })(),
  firstRaw: first.raw,
}));
''';

void main() {
  final node = Process.runSync('which', ['node']).exitCode == 0;

  test('cuts sentences, keeps abbreviations whole and leaves out what is not read', () async {
    final dir = await Directory.systemTemp.createTemp('tts-page-js-');
    addTearDown(() => dir.delete(recursive: true));
    final harness = File('${dir.path}/harness.js')..writeAsStringSync(_harness);
    final script = File('${dir.path}/tts.js')..writeAsStringSync(forkTtsBootstrap(0xFFFFCC00, words: true));
    final result = await Process.run('node', [harness.path, script.path]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final out = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    final texts = (out['texts'] as List).cast<String>();

    expect(texts[0], 'Dr. Hale waited at the far end.');
    // Runs of space are folded for the voice...
    expect(texts[1], 'The rain had stopped.');
    // ...and mapped back to the page's own letters.
    expect(out['rawHad'], 'had');
    // The page number and the note marker are not read.
    expect(texts[2], 'Before the break and after it.');
    expect(texts, isNot(contains('Nobody hears this.')));
    expect(texts, isNot(contains('Nor this.')));
    expect(texts[3], 'Chapter Two');
    // A run with no full stop is cut so no one utterance is too long.
    final words = texts.sublist(4);
    expect(words.length, greaterThan(1));
    expect(words.every((t) => t.length <= 600), isTrue);
    expect(words.join(' ').split(' ').length, 200);
  }, skip: node ? false : 'node is not installed');
}
