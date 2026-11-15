import 'package:absorb/services/fork/home_prefs.dart';
import 'package:absorb/services/user_account_service.dart';
import 'package:absorb/widgets/fork/shelf_cover_frames.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _defaults = (coverSize: 'medium', titles: true, authors: true);

Map<String, dynamic> _book() => {'id': 'b', 'media': {'metadata': {'title': 'T'}}};

/// The covers of a one-book shelf at 400 px wide, on Home or in a sheet.
Future<ForkDashboardCovers> _covers(WidgetTester tester, {bool home = true}) async {
  late ForkDashboardCovers covers;
  await tester.pumpWidget(MediaQuery(
    data: const MediaQueryData(size: Size(400, 800)),
    child: Builder(builder: (context) {
      covers = ForkDashboardCovers.of(context, [_book()], 1.0, home: home);
      return const SizedBox();
    }),
  ));
  return covers;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ForkHomePrefs.holdLookFor = null;
    ForkHomePrefs.look.value = _defaults;
  });

  test('the look defaults to medium covers with titles and authors', () async {
    ForkHomePrefs.look.value = (coverSize: 'large', titles: false, authors: false);
    await ForkHomePrefs.load();
    expect(ForkHomePrefs.look.value, _defaults);
    expect(ForkHomePrefs.coverScale, 1.0);
  });

  test('a saved look is read back, and an unknown size falls back to medium', () async {
    await ForkHomePrefs.setLook((coverSize: 'large', titles: false, authors: true));
    ForkHomePrefs.look.value = _defaults;
    await ForkHomePrefs.load();
    expect(ForkHomePrefs.look.value, (coverSize: 'large', titles: false, authors: true));
    expect(ForkHomePrefs.coverScale, 1.3);

    SharedPreferences.setMockInitialValues({'fork_home_cover_size': 'huge'});
    await ForkHomePrefs.load();
    expect(ForkHomePrefs.look.value.coverSize, 'medium');
  });

  test('an edit holds the look for its own account only', () async {
    await ForkHomePrefs.setLook((coverSize: 'large', titles: true, authors: true));
    final draft = (coverSize: 'small', titles: false, authors: true);

    ForkHomePrefs.holdLookFor = UserAccountService().activeScopeKey;
    ForkHomePrefs.look.value = draft;
    await ForkHomePrefs.load();
    expect(ForkHomePrefs.look.value, draft, reason: 'the edited account keeps its draft');

    ForkHomePrefs.holdLookFor = 'another-account';
    await ForkHomePrefs.load();
    expect(ForkHomePrefs.look.value.coverSize, 'large', reason: 'a different account loads its saved look');
  });

  test('only Home cards (with a slot) hide their text', () {
    ForkHomePrefs.look.value = (coverSize: 'medium', titles: false, authors: false);
    expect(forkCardShowsTitle(null), isTrue);
    expect(forkCardShowsAuthor(null), isTrue);
    expect(forkCardShowsTitle(1.0), isFalse);
    expect(forkCardShowsAuthor(1.0), isFalse);
  });

  testWidgets('cover size scales Home tiles but not a shelf sheet', (tester) async {
    final medium = (await _covers(tester)).tileWidth;
    ForkHomePrefs.look.value = (coverSize: 'small', titles: true, authors: true);
    expect((await _covers(tester)).tileWidth, closeTo(medium * 0.8, 0.001));
    ForkHomePrefs.look.value = (coverSize: 'large', titles: false, authors: false);
    final sheet = await _covers(tester, home: false);
    expect(sheet.tileWidth, closeTo(medium, 0.001));
    expect(sheet.showTitle && sheet.showAuthor, isTrue);
  });

  testWidgets('a shelf row loses exactly the hidden lines', (tester) async {
    const full = 50.0, title = 20.0, author = 14.0;
    final cases = {
      (true, true): full,
      (false, true): full - title,
      (true, false): full - author,
      (false, false): 0.0,
    };
    for (final MapEntry(key: (t, a), value: want) in cases.entries) {
      ForkHomePrefs.look.value = (coverSize: 'medium', titles: t, authors: a);
      expect((await _covers(tester)).textHeight(full, title, author), want, reason: 'titles $t, authors $a');
    }
  });

  testWidgets('a Continue row drops the hidden title and author lines', (tester) async {
    const scaler = TextScaler.noScaling;
    const titleLine = 12 * 1.2, authorLine = 2 + 16.0;
    final both = (await _covers(tester)).heroRowHeight(scaler);
    final cover = (await _covers(tester)).coverHeight;
    expect(both, closeTo(cover + 14 + 16 + titleLine + authorLine, 0.001));

    ForkHomePrefs.look.value = (coverSize: 'medium', titles: false, authors: true);
    expect((await _covers(tester)).heroRowHeight(scaler), closeTo(both - titleLine, 0.001));
    ForkHomePrefs.look.value = (coverSize: 'medium', titles: true, authors: false);
    expect((await _covers(tester)).heroRowHeight(scaler), closeTo(both - authorLine, 0.001));
    ForkHomePrefs.look.value = (coverSize: 'medium', titles: false, authors: false);
    expect((await _covers(tester)).heroRowHeight(scaler), closeTo(cover + 14 + 6, 0.001));
  });
}
