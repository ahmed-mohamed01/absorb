import 'package:absorb/widgets/fork/scroll_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final played = <String>[];
  setUp(() {
    played.clear();
    ForkHaptics.debugReset();
    ForkHaptics.enabled = true;
    ForkHaptics.edgeBump = true;
    ForkHaptics.homeTicks = true;
  });
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  Future<ScrollController> pump(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.absorb.fork_haptics'),
      (call) async {
        played.add((call.arguments as Map)['kind'] as String);
        return null;
      },
    );
    final controller = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        builder: forkScrollHapticsBuilder,
        home: NotificationListener<ScrollNotification>(
          onNotification: (n) => forkScrollTick(n, spacing: 100),
          child: ListView(
            controller: controller,
            physics: const ClampingScrollPhysics(),
            children: [
              for (var i = 0; i < 60; i++)
                SizedBox(height: 100, child: Text('$i')),
            ],
          ),
        ),
      ),
    );
    return controller;
  }

  testWidgets('the app moving a list plays nothing', (tester) async {
    final controller = await pump(tester);
    controller.jumpTo(2000);
    await tester.pump();
    controller.jumpTo(0);
    await tester.pump();
    expect(played, isEmpty);
  }, variant: android);

  testWidgets('a finger scroll ticks per item, a fling bumps the end once', (
    tester,
  ) async {
    await pump(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(played, isNotEmpty);
    expect(played.toSet(), {'segmentTick'});
    played.clear();
    ForkHaptics.debugReset();
    // Ticks off, so what plays is the bump.
    ForkHaptics.homeTicks = false;
    // A short flick back that the fling carries into the top.
    await tester.fling(find.byType(ListView), const Offset(0, 200), 8000);
    await tester.pumpAndSettle();
    expect(played, ['segmentTick']);
  }, variant: android);
}
