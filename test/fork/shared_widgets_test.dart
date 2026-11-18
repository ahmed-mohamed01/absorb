import 'package:absorb/l10n/app_localizations.dart';
import 'package:absorb/widgets/fork/load_failed.dart';
import 'package:absorb/widgets/fork/segmented.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  testWidgets('ForkSegmented calls onChanged with the tapped value', (
    tester,
  ) async {
    final changes = <int>[];
    await tester.pumpWidget(
      _host(
        ForkSegmented<int>(
          segments: const [
            ForkSegment(0, 'Year'),
            ForkSegment(1, 'Sort', count: 3),
            ForkSegment(2, 'Filter'),
          ],
          selected: 0,
          onChanged: changes.add,
        ),
      ),
    );

    await tester.tap(find.text('Filter'));
    await tester.tap(find.text('Year'));
    expect(changes, [2], reason: 'the selected segment does not call back');
    expect(find.text('Sort  3'), findsOneWidget);
  });

  testWidgets('ForkSegmented draws counts above labels', (tester) async {
    await tester.pumpWidget(
      _host(
        ForkSegmented<String?>(
          countAbove: true,
          segments: const [
            ForkSegment(null, 'All', count: 7),
            ForkSegment('a', 'Earned', count: 2),
          ],
          selected: null,
          onChanged: (_) {},
        ),
      ),
    );
    expect(find.text('7'), findsOneWidget);
    expect(find.text('Earned'), findsOneWidget);
  });

  testWidgets('ForkLoadFailed retry calls onRetry', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      _host(
        ForkLoadFailed(
          icon: Icons.cloud_off_rounded,
          message: "Couldn't load.",
          onRetry: () => retries++,
        ),
      ),
    );

    expect(find.text("Couldn't load."), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    expect(retries, 1);
  });
}
