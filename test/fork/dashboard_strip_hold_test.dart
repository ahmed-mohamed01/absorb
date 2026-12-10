import 'package:absorb/providers/auth_provider.dart';
import 'package:absorb/providers/library_provider.dart';
import 'package:absorb/widgets/fork/dashboard_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _home(bool hold) => MultiProvider(
  providers: [
    ChangeNotifierProvider(create: (_) => AuthProvider()),
    ChangeNotifierProvider(create: (_) => LibraryProvider()),
  ],
  child: MaterialApp(
    home: ForkDashboardWidgetStrip(
      hold: hold,
      refreshTick: 0,
      onOpenBook: (_) {},
      onOpenPlayer: () {},
      onOpenStats: () {},
      coverUrl: (_) => null,
    ),
  ),
);

bool _hidden(WidgetTester tester) => tester
    .widget<Offstage>(
      find
          .descendant(
            of: find.byType(ForkDashboardWidgetStrip),
            matching: find.byType(Offstage),
          )
          .first,
    )
    .offstage;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'the strip waits for the first shelf load, then stays through reloads',
    (tester) async {
      await tester.pumpWidget(_home(true));
      expect(_hidden(tester), isTrue);

      await tester.pumpWidget(_home(false));
      expect(_hidden(tester), isFalse);

      // A later reload with no shelves sets the library loading again; the
      // strip must not blink away.
      await tester.pumpWidget(_home(true));
      expect(_hidden(tester), isFalse);
    },
  );
}
