import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:absorb/l10n/app_localizations.dart';
import 'package:absorb/l10n/fork/lectern_strings.dart';

final _word = RegExp(r'\bAbsorb\b');

void main() {
  test('English names the app Lectern', () async {
    final l = await forkLecternStringsDelegate.load(const Locale('en'));
    expect(l.appVersionFormat('1.0'), 'Lectern v1.0');
    expect(l.welcomeToAbsorb, 'Welcome to Lectern');
    expect(l.authSetRedirectUrisInfo, contains('lectern://oauth'));
    expect(l.authSetRedirectUrisInfo, isNot(contains('absorb://')));
  });

  test('every language shows the Lectern wordmark', () async {
    for (final locale in AppLocalizations.supportedLocales) {
      final l = await forkLecternStringsDelegate.load(locale);
      expect(l.appTitle, 'L E C T E R N', reason: '$locale');
    }
  });

  test('the play verb keeps its wording', () async {
    final l = await forkLecternStringsDelegate.load(const Locale('en'));
    final b = await AppLocalizations.delegate.load(const Locale('en'));
    expect(l.absorb, 'Absorb');
    expect(l.absorbAgain, b.absorbAgain);
  });

  test('every language names the app Lectern and keeps the verb', () async {
    for (final code in ['en', 'it', 'ja', 'de']) {
      final locale = Locale(code);
      final l = await forkLecternStringsDelegate.load(locale);
      final b = lookupAppLocalizations(locale);
      expect(l.welcomeToAbsorb, contains('Lectern'), reason: code);
      expect(l.loginRedirectUri, contains('lectern://oauth'), reason: code);
      expect(
        l.authSetRedirectUrisInfo,
        isNot(contains('absorb://')),
        reason: code,
      );
      expect(l.absorb, b.absorb, reason: code);
    }
  });

  test(
    'no language keeps the Absorb app name in the sampled strings',
    () async {
      for (final locale in AppLocalizations.supportedLocales) {
        final l = await forkLecternStringsDelegate.load(locale);
        final samples = [
          l.welcomeToAbsorb,
          l.loginRedirectUri,
          l.authSetRedirectUrisInfo,
          l.appVersionFormat('1.0'),
          l.whatsNewTitle,
          l.betaLoggingContent,
        ];
        for (final s in samples) {
          expect(s, isNot(matches(_word)), reason: '$locale: $s');
          expect(s, isNot(contains('absorb://')), reason: '$locale: $s');
        }
      }
    },
  );

  testWidgets('works as the first delegate in a MaterialApp', (tester) async {
    late String text;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: [
          forkLecternStringsDelegate,
          ...AppLocalizations.localizationsDelegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            text = AppLocalizations.of(context)!.welcomeToAbsorb;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(text, 'Welcome to Lectern');
  });
}
