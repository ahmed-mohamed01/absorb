import 'package:absorb/main.dart' show flatNotifier, gradientIntensityNotifier;
import 'package:absorb/services/fork/theme/bo_theme.dart';
import 'package:absorb/services/fork/theme/theme_store.dart';
import 'package:absorb/widgets/cover_glow.dart';
import 'package:absorb/widgets/fork/shelf_sheet_frame.dart';
import 'package:absorb/widgets/fork/theme/backdrop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(ForkTheme.resetForTest);

  final theme = ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.amber, brightness: Brightness.dark),
    scaffoldBackgroundColor: const Color(0xFF101010),
  );

  Future<List<Decoration>> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: const Scaffold(body: ForkShelfSheetFrame(child: Text('content'))),
      ),
    );
    expect(find.text('content'), findsOneWidget);
    return tester
        .widgetList<DecoratedBox>(
          find.descendant(of: find.byType(ForkShelfSheetFrame), matching: find.byType(DecoratedBox)),
        )
        .map((b) => b.decoration)
        .toList();
  }

  tearDown(() {
    flatNotifier.value = false;
    gradientIntensityNotifier.value = 0.06;
  });

  testWidgets('the sheet wears the theme\'s page background, as Home does', (tester) async {
    ForkTheme.applyTemplate(boThemeTemplates.first);
    final decorations = await pump(tester);
    expect(decorations.whereType<ForkBackdropDecoration>(), hasLength(1));
  });

  testWidgets('under the Absorb theme the sheet keeps upstream\'s cover glow', (tester) async {
    final decorations = await pump(tester);
    expect(decorations.whereType<ForkBackdropDecoration>(), isEmpty);
    expect(find.byType(CoverGlow), findsOneWidget);
  });

  testWidgets('the sheet follows a background change without anything else rebuilding it', (tester) async {
    ForkTheme.applyTemplate(boThemeTemplates.first);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: ForkThemeScope(
          child: const Scaffold(body: ForkShelfSheetFrame(child: Text('content'))),
        ),
      ),
    );
    ForkBackdropDecoration backdrop() => tester
        .widgetList<DecoratedBox>(
          find.descendant(of: find.byType(ForkShelfSheetFrame), matching: find.byType(DecoratedBox)),
        )
        .map((b) => b.decoration)
        .whereType<ForkBackdropDecoration>()
        .single;
    expect(backdrop().pattern, 'vinyl');
    ForkTheme.setBackground('dots');
    await tester.pump();
    expect(backdrop().pattern, 'dots');
  });

  testWidgets('the flat background paints no glow, as on Home', (tester) async {
    flatNotifier.value = true;
    final decorations = await pump(tester);
    expect(decorations.whereType<ForkBackdropDecoration>(), isEmpty);
    expect(find.byType(CoverGlow), findsNothing);
  });
}
