import 'package:absorb/services/fork/library_flow.dart';
import 'package:absorb/l10n/app_localizations.dart';
import 'package:absorb/services/wording.dart';
import 'package:flutter/widgets.dart';
import 'package:absorb/widgets/nav_hold_options.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the narration toast names the Play button in English', () {
    expect(
      forkNarrationDownloadStarted(lookupAppLocalizations(const Locale('en'))),
      isNot(contains('Absorb')),
    );
    final de = lookupAppLocalizations(const Locale('de'));
    expect(forkNarrationDownloadStarted(de), de.narrationDownloadStarted);
  });

  test('plain wording is forced in English only', () {
    expect(forkForcePlainWording('en'), isTrue);
    expect(forkForcePlainWording('en_US'), isTrue);
    expect(forkForcePlainWording('de'), isFalse);
    expect(forkForcePlainWording('pt_BR'), isFalse);
  });

  test('English shows plain words even if classic wording was off', () {
    final before = classicWordingNotifier.value;
    addTearDown(() => classicWordingNotifier.value = before);
    classicWordingNotifier.value = false;
    expect(
      Wording.from(lookupAppLocalizations(const Locale('en'))).absorb,
      'Play',
    );
    final de = lookupAppLocalizations(const Locale('de'));
    expect(Wording.from(de).absorb, de.absorb);
  });

  test('ReadMeABook nav hold actions are never offered', () {
    for (final id in ['rmabSearch', 'rmabRequests', 'rmabWeb']) {
      expect(
        navHoldIdAvailable(
          id,
          admin: NavHoldAdmin.none,
          rmabConfigured: true,
          rmabWeb: true,
        ),
        isFalse,
        reason: id,
      );
    }
    expect(
      navHoldIdAvailable(
        'bookmarks',
        admin: NavHoldAdmin.none,
        rmabConfigured: true,
        rmabWeb: true,
      ),
      isTrue,
    );
  });

  test('the Podcast tab settings show only off BookOrbit', () {
    addTearDown(() => ForkLibraryFlow.unifiedAbsorbing = false);
    ForkLibraryFlow.unifiedAbsorbing = false;
    expect(forkShowPodcastTab, isTrue);
    ForkLibraryFlow.unifiedAbsorbing = true;
    expect(forkShowPodcastTab, isFalse);
  });

  test('the hidden switches stay hidden', () {
    expect(kForkShowGoodreadsToggle, isFalse);
  });
}
