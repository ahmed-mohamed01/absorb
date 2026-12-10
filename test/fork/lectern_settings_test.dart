import 'package:absorb/providers/auth_provider.dart';
import 'package:absorb/services/fork/fork_settings.dart';
import 'package:absorb/services/fork/haptics.dart';
import 'package:absorb/widgets/fork/fork_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _page() => ChangeNotifierProvider(
  create: (_) => AuthProvider(),
  child: const MaterialApp(home: ForkSettingsScreen()),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ForkSettings.ownCoverShapes = true;
    ForkSettings.unattendedNightOnly = true;
    ForkHaptics.enabled = true;
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();
  }

  testWidgets('shows the four groups, Watchlist only on BookOrbit', (
    tester,
  ) async {
    await pump(tester);
    for (final label in [
      'Library',
      'Listening while away',
      'Haptics',
      'Features',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Text to speech'), findsOneWidget);
    expect(find.text('Watchlist'), findsNothing);
  });

  testWidgets('a switch line says what its current state does', (tester) async {
    await pump(tester);
    expect(find.text('Ebooks portrait, audiobooks square'), findsOneWidget);
    await tester.tap(find.text("Show each book's own cover shape"));
    await tester.pumpAndSettle();
    expect(ForkSettings.ownCoverShapes, isFalse);
    expect(
      find.text("Every cover follows the library's shape"),
      findsOneWidget,
    );
  });

  testWidgets('night hours show only while Only at night is on', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Night hours'), findsOneWidget);
    await tester.tap(find.text('Only at night'));
    await tester.pumpAndSettle();
    expect(find.text('Night hours'), findsNothing);
    expect(find.text('Checks run at any hour'), findsOneWidget);
  });

  testWidgets('haptic rows hide when vibration is off', (tester) async {
    await pump(tester);
    expect(find.text('Vibrate on taps'), findsOneWidget);
    await tester.tap(find.text('Vibration feedback'));
    await tester.pumpAndSettle();
    expect(find.text('Vibrate on taps'), findsNothing);
    expect(find.text('No vibration in the app'), findsOneWidget);
  });
}
