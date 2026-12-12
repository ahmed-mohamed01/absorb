import 'package:absorb/l10n/app_localizations.dart';
import 'package:absorb/providers/auth_provider.dart';
import 'package:absorb/providers/library_provider.dart';
import 'package:absorb/services/audio_player_service.dart';
import 'package:absorb/widgets/absorbing_card.dart';
import 'package:absorb/widgets/absorbing_shared.dart';
import 'package:absorb/widgets/card_buttons.dart';
import 'package:absorb/widgets/card_edge_progress_bar.dart';
import 'package:absorb/widgets/expressive.dart';
import 'package:absorb/widgets/fork/player_widget_flags.dart';
import 'package:absorb/widgets/fork/wavy_scrubber.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    expressiveNotifier.value = true;
  });

  Future<void> pumpPlayer(WidgetTester tester, Size size) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => LibraryProvider()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Material(
            child: AbsorbingCard(
              item: const {
                'id': 'book-1',
                'libraryId': 'lib-1',
                'media': {
                  'duration': 3600.0,
                  'metadata': {'title': 'A book', 'authorName': 'An author'},
                  'chapters': [
                    {'id': 0, 'start': 0.0, 'end': 1800.0, 'title': 'One'},
                    {'id': 1, 'start': 1800.0, 'end': 3600.0, 'title': 'Two'},
                  ],
                },
              },
              player: AudioPlayerService(),
              presentation: AbsorbingCardPresentation.fullScreen,
            ),
          ),
        ),
      ),
    );
    // The buttons grow over a few frames, once the layout has been measured.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the full player keeps a smaller cover and card-size buttons', (
    tester,
  ) async {
    await pumpPlayer(tester, const Size(449, 1000));
    expect(tester.takeException(), isNull);

    final cover = tester.getRect(find.byType(CoverPlaceholder).first);
    // 1 dp of border and 4 dp of padding on each side.
    expect(cover.width, closeTo((449 - 10) * 0.82, 0.1));
    expect(cover.height, closeTo(cover.width, 0.1));

    expect(
      tester.getRect(find.byType(ExpressivePlayShape)).width,
      closeTo(65, 0.1),
    );
    final boxes = find.byType(ExpressiveControlBox);
    expect(
      [for (var i = 0; i < 4; i++) tester.getRect(boxes.at(i)).width],
      [
        for (final w in [52.0, 60.0, 60.0, 52.0]) closeTo(w, 0.1),
      ],
    );
    expect(
      tester.getRect(find.byType(PlayerSpeedPill)).width,
      closeTo(72, 0.1),
    );

    // The outer circles, drawn at 84% of their box, line up with the top bar.
    const drawnInside = 52 * (1 - 0.84) / 2;
    final close = tester.getRect(
      find
          .ancestor(
            of: find.byIcon(Icons.keyboard_arrow_down_rounded),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(
      tester.getRect(boxes.at(0)).left + drawnInside,
      closeTo(close.left, 0.5),
    );
    expect(
      tester.getRect(boxes.at(3)).right - drawnInside,
      closeTo(449 - close.left, 0.5),
    );

    // So do the times under both progress bars.
    final elapsed = find.text('00:00');
    expect(elapsed, findsNWidgets(2));
    expect(tester.getRect(elapsed.at(0)).left, closeTo(close.left, 0.5));
    expect(tester.getRect(elapsed.at(1)).left, closeTo(close.left, 0.5));
    expect(
      tester.getRect(find.text('-01:00:00')).right,
      closeTo(449 - close.left, 0.5),
    );
    expect(
      tester.getRect(find.text('-30:00')).right,
      closeTo(449 - close.left, 0.5),
    );

    final strip = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is EdgeProgressPainter,
    );
    expect(tester.getRect(strip).height, closeTo(5, 0.1));
    expect(
      tester.getRect(strip).bottom,
      lessThan(tester.getRect(elapsed.at(0)).top),
    );
  });

  testWidgets('a short phone still fits the cover and buttons', (tester) async {
    await pumpPlayer(tester, const Size(360, 640));
    expect(tester.takeException(), isNull);
    final cover = tester.getRect(find.byType(CoverPlaceholder).first);
    final play = tester.getRect(find.byType(ExpressivePlayShape));
    expect(cover.width, greaterThan(0));
    expect(cover.bottom, lessThan(play.top));
    expect(
      tester.getRect(find.byType(PlayerSpeedPill)).bottom,
      lessThanOrEqualTo(640),
    );
  });

  testWidgets('rectangular covers share the same edges', (tester) async {
    await tester.runAsync(() => PlayerSettings.setRectangleCovers(true));
    await pumpPlayer(tester, const Size(449, 1000));
    expect(tester.takeException(), isNull);
    final cover = tester.getRect(find.byType(CoverPlaceholder).first);
    expect(cover.height, closeTo(cover.width * 1.5, 0.1));

    final left = tester.getRect(find.byType(PlayerSpeedPill)).left;
    final strip = tester.getRect(find.byType(CardEdgeProgressBar));
    expect(strip.left, closeTo(left, 0.5));
    expect(strip.right, closeTo(449 - left, 0.5));
    final bar = tester.getRect(find.byType(ForkWavyChapterBar));
    expect(bar.left, closeTo(left, 0.5));
    expect(bar.right, closeTo(449 - left, 0.5));
    for (final time in find.text('00:00').evaluate()) {
      expect(
        tester.getRect(find.byWidget(time.widget)).left,
        closeTo(left, 0.5),
      );
    }
  });

  testWidgets('long skip buttons keep their tap areas on a narrow phone', (
    tester,
  ) async {
    await tester.runAsync(() => PlayerSettings.setLongSkipButtons(true));
    await pumpPlayer(tester, const Size(360, 800));
    expect(tester.takeException(), isNull);
    final boxes = find.byType(ExpressiveControlBox);
    expect(boxes, findsNWidgets(6));
    // The two skip pairs; upstream draws the chapter buttons at 46 here.
    for (var i = 1; i < 5; i++) {
      expect(tester.getRect(boxes.at(i)).width, greaterThan(47.99));
    }
    expect(
      tester.getRect(find.byType(ExpressivePlayShape)).width,
      greaterThan(47.99),
    );
  });

  test('the playback buttons are pulled in only when there is room', () {
    double inset(
      double width, {
      bool longSkip = false,
      bool playButton = true,
      double grow = 1,
    }) => forkPlayerControlsInset(
      grow: grow,
      width: width,
      longSkip: longSkip,
      playButton: playButton,
    );
    expect(inset(338), 6);
    expect(inset(427, longSkip: true), 6);
    expect(inset(338, longSkip: true), 0);
    expect(inset(338, longSkip: true, playButton: false), 6);
    expect(inset(293), 2);
    expect(inset(200), 0);
    expect(inset(427, grow: 0), 0);
    expect(inset(427, grow: 0.5), 3);
  });
}
