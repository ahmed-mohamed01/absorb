import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/narration_words.dart';
import 'package:flutter_test/flutter_test.dart';

// Runs the read along page script under node with a stand-in for the page,
// so the calm switch is checked by what it does, not by its text.
const _harness = r'''
const fs = require('fs');
const vm = require('vm');
const ctx = {};
ctx.window = ctx;
vm.createContext(ctx);
vm.runInContext(
  'var MO = { clear: function() {}, css: function() { return ""; } };' +
    fs.readFileSync(process.argv[2], 'utf8') + ';\nthis.MO = MO;',
  ctx);
const MO = ctx.MO;
const classes = new Set();
const layer = { classList: {
  toggle: (c, on) => { if (on) classes.add(c); else classes.delete(c); },
} };

MO.calm(true);
const beforeLayer = MO.calmed;
MO.fx = { layer: layer };
MO.calm(true);
const onLayer = classes.has('absorb-mo-calm');
// What forkNarrationCalmSource sends, run against the page's own object.
ctx.__absorbMO = MO;
vm.runInContext(process.argv[3], ctx);
console.log(JSON.stringify({
  beforeLayer: beforeLayer,
  onLayer: onLayer,
  offLayer: classes.has('absorb-mo-calm'),
  offFlag: MO.calmed,
}));
''';

// Prints the CSS the page script builds for Glide by word.
const _cssHarness = r'''
const fs = require('fs');
const vm = require('vm');
const ctx = {};
ctx.window = ctx;
vm.createContext(ctx);
vm.runInContext(
  'var MO = { clear: function() {}, css: function() { return ""; } };' +
    fs.readFileSync(process.argv[2], 'utf8') + ';\nthis.MO = MO;',
  ctx);
const MO = ctx.MO;
MO.hlOk = true;
MO.eink = false;
MO.hlStyle = 'glide';
MO.wordMode = true;
console.log(JSON.stringify({ css: MO.css() }));
''';

void main() {
  final node = Process.runSync('which', ['node']).exitCode == 0;

  test('the word mark slides at a constant speed', () async {
    final dir = await Directory.systemTemp.createTemp('narration-slide-js-');
    addTearDown(() => dir.delete(recursive: true));
    final harness = File('${dir.path}/harness.js')
      ..writeAsStringSync(_cssHarness);
    final script = File('${dir.path}/words.js')
      ..writeAsStringSync(forkNarrationWordScript);
    final result = await Process.run('node', [harness.path, script.path]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final css =
        (jsonDecode(result.stdout as String) as Map<String, dynamic>)['css']
            as String;
    final rule = RegExp(
      r'\.absorb-mo-pill, #absorb-mo-fx \.absorb-mo-glow \{ opacity: 0; transition: ([^}]+)\}',
    ).firstMatch(css)?.group(1);
    expect(rule, isNotNull, reason: css);
    // The web view shows about 30 of these frames a second, so a curve that
    // does most of the move at once reads as a jump.
    for (final moved in ['transform', 'width', 'height']) {
      expect(rule, contains('$moved 200ms linear'));
    }
    expect(rule, contains('opacity 220ms cubic-bezier('));
  }, skip: node ? false : 'node is not installed');

  test('calm marks the highlight layer still and lifts again', () async {
    final dir = await Directory.systemTemp.createTemp('narration-calm-js-');
    addTearDown(() => dir.delete(recursive: true));
    final harness = File('${dir.path}/harness.js')..writeAsStringSync(_harness);
    final script = File('${dir.path}/words.js')
      ..writeAsStringSync(forkNarrationWordScript);
    final result = await Process.run('node', [
      harness.path,
      script.path,
      forkNarrationCalmSource(false),
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final out = jsonDecode(result.stdout as String) as Map<String, dynamic>;

    // Remembered before the layer exists, so a new layer starts calm.
    expect(out['beforeLayer'], isTrue);
    expect(out['onLayer'], isTrue);
    expect(out['offLayer'], isFalse);
    expect(out['offFlag'], isFalse);
  }, skip: node ? false : 'node is not installed');
}
