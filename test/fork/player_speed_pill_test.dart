import 'package:absorb/l10n/app_localizations.dart';
import 'package:absorb/services/audio_player_service.dart';
import 'package:absorb/widgets/card_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpPill(WidgetTester tester, {String? libraryId}) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: PlayerSpeedPill(
          player: AudioPlayerService(),
          accent: Colors.teal,
          isActive: false,
          itemId: 'book-1',
          libraryId: libraryId,
        ),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }

  testWidgets("a paused book shows its library's default speed", (tester) async {
    await tester.runAsync(() => PlayerSettings.setSpeedOverride('lib-a', 1.5));
    await pumpPill(tester, libraryId: 'lib-a');
    expect(find.text('1.5x'), findsOneWidget);
  });

  testWidgets('a book of a library with no override shows the global default', (tester) async {
    await tester.runAsync(() => PlayerSettings.setSpeedOverride('lib-a', 1.5));
    await pumpPill(tester, libraryId: 'lib-b');
    expect(find.text('1x'), findsOneWidget);
  });
}
