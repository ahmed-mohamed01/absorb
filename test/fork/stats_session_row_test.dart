import 'package:absorb/services/api_service.dart';
import 'package:absorb/widgets/fork/stats_session_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(WidgetTester tester, {required double width, double scale = 1, String? mediaPlayer}) async {
    tester.view.physicalSize = Size(width * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: ForkStatsSessionRow(
            api: null,
            session: {'libraryItemId': 'b1', 'mediaPlayer': ?mediaPlayer},
            title: 'The Extraordinarily Long and Winding Title of a Book That Never Seems to End, Volume Twelve',
            author: 'Bartholomew Montgomery-Fitzgerald, Anastasia Vanderbilt-Rockefeller',
            facts: '12 minutes ago · 11h 59m',
            onTap: () {},
          ),
        ),
      ),
    ));
  }

  testWidgets('a long title and author stay in two lines without overflowing', (tester) async {
    for (final width in [320.0, 411.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        await pump(tester, width: width, scale: scale);
        expect(tester.takeException(), isNull, reason: 'width $width, scale $scale');
      }
    }
    await pump(tester, width: 320, mediaPlayer: ApiService.readingMediaPlayer);
    expect(tester.takeException(), isNull);
    final title = tester.widget<Text>(find.byWidgetPredicate((w) => w is Text && w.textSpan != null));
    expect(title.maxLines, 2);
    expect(title.overflow, TextOverflow.ellipsis);
  });
}
