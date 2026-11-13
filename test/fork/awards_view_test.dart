import 'package:absorb/l10n/app_localizations.dart';
import 'package:absorb/providers/auth_provider.dart';
import 'package:absorb/screens/fork/awards_view.dart';
import 'package:absorb/services/achievements.dart';
import 'package:absorb/services/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Api extends ApiService {
  _Api() : super(baseUrl: 'http://bookorbit.test', token: 't');

  AchievementCatalogue? catalogue;
  bool? enabled = true;

  @override
  Future<AchievementCatalogue?> achievements({bool fresh = false}) async => catalogue;
  @override
  Future<List<AchievementHint>> achievementHints() async => const [];
  @override
  Future<bool?> achievementsEnabled() async => enabled;
}

class _Auth extends AuthProvider {
  _Auth(this.api);
  final ApiService api;
  @override
  ApiService? get apiService => api;
  @override
  String? get activeServerUrl => 'http://bookorbit.test';
  @override
  String? get userId => 'reader';
}

Widget _app(Widget child, {bool reduceMotion = false, double width = 400, double textScale = 1}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion, textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Center(
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  ),
);

Achievement _a(
  String key, {
  String? group,
  int? tier,
  AchievementRarity rarity = AchievementRarity.common,
  bool earned = false,
  DateTime? at,
  double? threshold,
  double? progress,
  bool hidden = false,
  int order = 0,
}) => Achievement(
  key: key,
  groupKey: group,
  tier: tier,
  category: 'library',
  name: 'Name $key',
  description: 'Do $key',
  iconName: 'library',
  rarity: rarity,
  earned: earned,
  awardedAt: at,
  threshold: threshold,
  currentProgress: progress,
  hidden: hidden,
  sortOrder: order,
);

void main() {
  final catalogue = AchievementCatalogue(
    achievements: [
      _a('seed', group: 'library_builder', tier: 1, earned: true, at: DateTime(2026, 10, 25), threshold: 50, order: 1),
      _a(
        'archivist',
        group: 'library_builder',
        tier: 2,
        rarity: AchievementRarity.rare,
        earned: true,
        at: DateTime(2026, 10, 25),
        threshold: 500,
        order: 1,
      ),
      _a(
        'alexandria',
        group: 'library_builder',
        tier: 3,
        rarity: AchievementRarity.legendary,
        threshold: 5000,
        progress: 1886,
        order: 1,
      ),
      _a('multi', rarity: AchievementRarity.rare, earned: true, at: DateTime(2026, 11, 1), order: 2),
      _a('sweeper', threshold: 4, progress: 3, order: 3),
      _a('secret', hidden: true, threshold: 10, progress: 9, order: 4),
      _a('untouched', threshold: 10, order: 5),
    ],
    totalEarned: 3,
    totalAvailable: 7,
  );

  test('recent unlocks are newest first, the higher tier first on the same day', () {
    final recent = forkAwardsRecent(catalogue.entries);
    expect(recent.map((u) => u.tier.key), ['multi', 'archivist', 'seed']);
    expect(recent[1].entry.isSet, isTrue);
  });

  test('rarity counts every tier', () {
    final by = forkAwardsByRarity(catalogue.achievements);
    expect(by[AchievementRarity.common], (earned: 1, total: 4));
    expect(by[AchievementRarity.rare], (earned: 2, total: 2));
    expect(by[AchievementRarity.legendary], (earned: 0, total: 1));
    expect(by[AchievementRarity.epic], (earned: 0, total: 0));
  });

  test('closest leaves out secrets and untouched ones and sorts by progress', () {
    final closest = forkAwardsClosest(catalogue.entries);
    expect(closest.map((e) => e.id), ['sweeper', 'library_builder']);
  });

  test('to go counts down in the set unit', () {
    expect(forkAwardsToGo(_a('x', threshold: 5000, progress: 1886), 'books', 'en'), '3,114 books to go');
    expect(forkAwardsToGo(_a('x', threshold: 4, progress: 3), 'books', 'en'), '1 book to go');
    expect(forkAwardsToGo(_a('x', threshold: 4, progress: 3), null, 'en'), '1 to go');
  });

  testWidgets('medals draw earned, locked with a ring, and secret', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Row(
            children: [
              ForkMedal(face: _a('a', earned: true), earned: true, size: 72),
              ForkMedal(face: _a('b', threshold: 4, progress: 3), earned: false, progress: 0.75),
              ForkMedal(face: _a('c', hidden: true), earned: false, size: 28),
              ForkMedal(face: _a('d', rarity: AchievementRarity.epic, earned: true), earned: true, hero: true),
              const ForkRarityTag(AchievementRarity.legendary),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    // A tap on the hero plays it again, and it settles again.
    await tester.tap(find.byType(GestureDetector).last);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('?'), findsOneWidget);
    expect(find.byType(ForkMedal), findsNWidgets(4));
    expect(find.text('Legendary'), findsOneWidget);
  });

  testWidgets('the sheet lists every tier of a set', (tester) async {
    final set = catalogue.entries.firstWhere((e) => e.isSet);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: ForkAwardSheet(entry: set)),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Name seed'), findsOneWidget);
    expect(find.text('Name alexandria'), findsOneWidget);
    expect(find.text('1,886 / 5,000 books'), findsOneWidget);
  });

  testWidgets('a hero plays its intro once per name, and a tap replays it', (tester) async {
    final face = _a('once', rarity: AchievementRarity.legendary, earned: true);
    Widget hero() => ForkMedal(face: face, earned: true, hero: true, playOnceAs: 'test-once');
    await tester.pumpWidget(_app(hero()));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    // Gone (scrolled away) and back: it stays at rest.
    await tester.pumpWidget(_app(const SizedBox()));
    await tester.pumpWidget(_app(hero()));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.tap(find.byType(ForkMedal));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('reduce motion stops a running hero, and turning it off later starts at rest', (tester) async {
    final face = _a('calm', earned: true);
    Widget hero() => ForkMedal(face: face, earned: true, hero: true);
    await tester.pumpWidget(_app(hero()));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(_app(hero(), reduceMotion: true));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.descendant(of: find.byType(ForkMedal), matching: find.byType(GestureDetector)), findsNothing);
    await tester.pumpWidget(_app(hero()));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('headings cut short rather than overflow at large text', (tester) async {
    for (final (width, scale) in [(292.0, 1.3), (252.0, 1.0), (330.0, 2.0)]) {
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => forkAwardsHeading(
              context,
              'Closest to unlocking',
              trailing: TextButton(
                onPressed: () {},
                child: const Text('In progress 12', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
          width: width,
          textScale: scale,
        ),
      );
      expect(tester.takeException(), isNull, reason: 'at $width wide, text x$scale');
    }
    // With room for both ends nothing is cut (the test font's letters are
    // squares, so it takes more room than on a phone).
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) =>
              forkAwardsHeading(context, 'Closest to unlocking', trailing: const Text('In progress 6', maxLines: 1)),
        ),
        width: 600,
      ),
    );
    final text = tester.renderObject<RenderParagraph>(find.text('Closest to unlocking'));
    expect(text.didExceedMaxLines, isFalse);
  });

  testWidgets('turning achievements off drops the kept medals', (tester) async {
    final api = _Api()..catalogue = catalogue;
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: _Auth(api),
        child: _app(const ForkAwardsView(tabs: SizedBox())),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Latest unlock'), findsOneWidget);
    api
      ..catalogue = null
      ..enabled = false;
    await tester.runAsync(ForkAwardsView.refresh);
    await tester.pump();
    expect(find.text('Latest unlock'), findsNothing);
    expect(find.text('Achievements turned off'), findsOneWidget);
    forkAwardsForget();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
