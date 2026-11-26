import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/sky_layout.dart';
import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/widgets/fork/constellations_sky.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

StoryGuide _guide() => StoryGuide.fromJson(
  jsonDecode(
        File('test/fork/fixtures/story_guide_payload.json').readAsStringSync(),
      )
      as Map<String, dynamic>,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

const ReaderCut _late = (s: 4, o: 100, placedQuotes: {}, matches: true);

void main() {
  testWidgets('a superseded Sky layout never shows the old graph', (
    tester,
  ) async {
    final oldGuide = _guide();
    final newGuide = StoryGuide.fromJson(const {});
    final pending = <Completer<SkyFrame>>[];
    Widget host(StoryGuide guide) => MaterialApp(
      home: Scaffold(
        body: ConstellationsSky(
          guide: guide,
          cut: _late,
          onOpenEntity: (_) {},
          loadLayout: (_, _) {
            final next = Completer<SkyFrame>();
            pending.add(next);
            return next.future;
          },
        ),
      ),
    );

    await tester.pumpWidget(host(oldGuide));
    expect(pending, hasLength(1));
    await tester.pumpWidget(host(newGuide));
    expect(pending, hasLength(1));

    pending.first.complete(layoutSkyFrame((oldGuide, _late)));
    await tester.pump();
    expect(pending, hasLength(2));
    expect(find.text('Violetta'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    pending.last.complete(layoutSkyFrame((newGuide, _late)));
    await tester.pump();
    expect(find.text('No ties yet up to this point.'), findsOneWidget);
  });

  testWidgets('Sky coalesces slider moves to the latest stop', (tester) async {
    final raw =
        jsonDecode(
              File(
                'test/fork/fixtures/story_guide_payload.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    (raw['sections'] as List).addAll([
      for (var s = 5; s <= 9; s++)
        {'s': s, 'h': '$s', 'chars': 100, 'title': 'Chapter $s'},
    ]);
    (raw['summaries'] as List).addAll([
      for (var s = 5; s <= 8; s++)
        {
          'through': {'s': s, 'end': true},
          'text': 'Summary $s',
        },
    ]);
    final guide = StoryGuide.fromJson(raw);
    const live = (s: 9, o: 50, placedQuotes: <String>{}, matches: true);
    final stops = skyStops(guide, live);
    final seen = <ReaderCut>[];
    final first = Completer<SkyFrame>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConstellationsSky(
            guide: guide,
            cut: live,
            onOpenEntity: (_) {},
            loadLayout: (guide, cut) async {
              seen.add(cut);
              if (seen.length == 1) return first.future;
              return layoutSkyFrame((guide, cut));
            },
          ),
        ),
      ),
    );
    final slide = tester.widget<Slider>(find.byType(Slider)).onChanged!;
    expect(stops.length, greaterThan(4));
    for (final index in [0, 1, 2, 3]) {
      slide(index.toDouble());
    }
    await tester.pump();
    expect(seen, [live]);
    first.complete(layoutSkyFrame((guide, live)));
    await tester.pumpAndSettle();
    expect(seen, [live, stops[3].cut]);
  });

  testWidgets('the slider starts at the live cut and only moves back', (
    tester,
  ) async {
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConstellationsSky(
            guide: _guide(),
            cut: (s: 4, o: 100, placedQuotes: const {}, matches: true),
            onOpenEntity: opened.add,
          ),
        ),
      ),
    );
    await _settle(tester);

    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.min, 0);
    expect(slider.value, slider.max);
    expect(slider.max, 1);
    expect(find.text('This page'), findsOneWidget);
    expect(find.text('Love'), findsOneWidget);

    slider.onChanged!(0);
    await _settle(tester);
    expect(find.text('End of Chapter 1'), findsOneWidget);
    expect(find.text('Love'), findsNothing);
    expect(find.text('Family'), findsOneWidget);

    await tester.tap(find.text('Violetta'));
    expect(opened, ['violetta']);
  });

  testWidgets('a cut at the first section has no slider', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConstellationsSky(
            guide: _guide(),
            cut: (s: 3, o: 200, placedQuotes: const {}, matches: true),
            onOpenEntity: (_) {},
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(find.byType(Slider), findsNothing);
    expect(find.text('Up to this page'), findsOneWidget);
  });
}
