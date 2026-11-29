import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _script =
    'packages/flutter_epub_viewer/lib/assets/webpage/html/fork/story-cut.js';

const _harness = r'''
const fs = require('fs');
const vm = require('vm');
const ctx = {
  window: {},
  Node: { DOCUMENT_POSITION_FOLLOWING: 4, DOCUMENT_POSITION_CONTAINED_BY: 16 },
  NodeFilter: { SHOW_TEXT: 4 },
};
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(process.argv[2], 'utf8'), ctx);

const text = (value) => ({ nodeType: 3, nodeValue: value });
const a = text('Anna ran. ');
const b = text('Ben hid. Anna ran again.');
const stale = text('Ben hid. Anna ran again.');
const hidden = text('body { color: red }');
const root = { contains: (n) => n === a || n === b || n === hidden };
const nodes = [a, b];

const live = 'Anna ran. Ben hid. Anna ran again.';
console.log(JSON.stringify({
  offsetFound: ctx.forkStoryLiveOffset(root, nodes, b, 4),
  offsetStale: ctx.forkStoryLiveOffset(root, nodes, stale, 4),
  offsetNotWalked: ctx.forkStoryLiveOffset(root, nodes, hidden, 2),
  placedBeforeLater: ctx.forkStoryPlaced(live, ['Anna ran', 'Ben hid'], 20),
  placedPastLater: ctx.forkStoryPlaced(live, ['Anna ran', 'Ben hid'], 33),
  placedMissing: ctx.forkStoryPlaced(live, ['Cid', ''], 34),
  slice: ctx.forkStoryPageSlice(live, 10, 18),
  sliceNoStart: ctx.forkStoryPageSlice(live, null, 9),
  sliceStartPastEnd: ctx.forkStoryPageSlice(live, 20, 9),
  sliceNoEnd: ctx.forkStoryPageSlice(live, 3, null),
  sliceLongEnd: ctx.forkStoryPageSlice(live, 19, 999),
}));
''';

void main() {
  final node = Process.runSync('which', ['node']).exitCode == 0;

  test('story-cut.js places quotes and offsets fail closed', () async {
    final dir = await Directory.systemTemp.createTemp('story-cut-js-');
    addTearDown(() => dir.delete(recursive: true));
    final harness = File('${dir.path}/harness.js')..writeAsStringSync(_harness);
    final result = await Process.run('node', [
      harness.path,
      File(_script).absolute.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final out = jsonDecode(result.stdout as String) as Map<String, dynamic>;

    expect(out['offsetFound'], 14);
    expect(out['offsetStale'], isNull);
    expect(out['offsetNotWalked'], isNull);
    expect(out['placedBeforeLater'], ['Ben hid']);
    expect(out['placedPastLater'], ['Anna ran', 'Ben hid']);
    expect(out['placedMissing'], isEmpty);
    expect(out['slice'], {'before': 'Anna ran. ', 'page': 'Ben hid.'});
    expect(out['sliceNoStart'], {'before': '', 'page': 'Anna ran.'});
    expect(out['sliceStartPastEnd'], {'before': '', 'page': 'Anna ran.'});
    expect(out['sliceNoEnd'], isNull);
    expect(out['sliceLongEnd'], {
      'before': 'Anna ran. Ben hid. ',
      'page': 'Anna ran again.',
    });
  }, skip: node ? false : 'node is not installed');
}
