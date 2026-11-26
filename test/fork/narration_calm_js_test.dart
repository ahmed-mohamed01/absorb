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

void main() {
  final node = Process.runSync('which', ['node']).exitCode == 0;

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
