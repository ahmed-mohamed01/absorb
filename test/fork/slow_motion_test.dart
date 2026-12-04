import 'package:absorb/widgets/fork/slow_motion.dart';
import 'package:absorb/widgets/fork/wavy_scrubber.dart';
import 'package:absorb/widgets/wavy_progress_indicator.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the phase steps about 30 times a second and loops', () {
    final phase = ForkSlowPhase(period: const Duration(seconds: 2));
    addTearDown(phase.dispose);
    var steps = 0;
    phase.addListener(() => steps++);
    expect(ForkSlowPhase.step, const Duration(milliseconds: 33));
    for (var i = 0; i < 30; i++) {
      phase.advance();
    }
    expect(steps, 30);
    expect(phase.value, closeTo(0.495, 0.001), reason: '990 ms of 2000');
    for (var i = 0; i < 31; i++) {
      phase.advance();
    }
    expect(phase.value, inInclusiveRange(0, 0.02), reason: 'wrapped past 1');
  });

  Widget host({
    required bool active,
    bool visible = true,
    bool reduce = false,
    required void Function(ValueListenable<double>) onPhase,
  }) =>
      MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: TickerMode(
          enabled: visible,
          child: ForkSlowMotion(
            period: const Duration(seconds: 2),
            active: active,
            builder: (context, phase) {
              onPhase(phase);
              return const SizedBox();
            },
          ),
        ),
      );

  testWidgets('slow motion runs from a timer, never a per-frame ticker', (
    tester,
  ) async {
    late ValueListenable<double> phase;
    var steps = 0;
    await tester.pumpWidget(host(active: true, onPhase: (p) => phase = p));
    phase.addListener(() => steps++);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(steps, 30);
    expect(tester.binding.transientCallbackCount, 0);

    // Not active: the wave holds where it was.
    await tester.pumpWidget(host(active: false, onPhase: (p) => phase = p));
    final held = phase.value;
    await tester.pump(const Duration(seconds: 1));
    expect(steps, 30);
    expect(phase.value, held);
  });

  testWidgets('slow motion stops while hidden, backgrounded or reduced', (
    tester,
  ) async {
    late ValueListenable<double> phase;
    var steps = 0;
    await tester.pumpWidget(host(active: true, onPhase: (p) => phase = p));
    phase.addListener(() => steps++);

    // A hidden tab or a covered route turns TickerMode off.
    await tester.pumpWidget(
      host(active: true, visible: false, onPhase: (p) => phase = p),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(steps, 0);
    await tester.pumpWidget(host(active: true, onPhase: (p) => phase = p));
    await tester.pump(const Duration(milliseconds: 330));
    expect(steps, 10);

    // The states arrive one at a time, as Android sends them.
    void lifecycle(List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);
    lifecycle(const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    await tester.pump(const Duration(seconds: 1));
    expect(steps, 10, reason: 'no timer wakes the app in the background');
    lifecycle(const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await tester.pump(const Duration(milliseconds: 330));
    expect(steps, 20);

    await tester.pumpWidget(
      host(active: true, reduce: true, onPhase: (p) => phase = p),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(steps, 20);
  });

  testWidgets('the chapter bar wave does not draw on every frame', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            height: 60,
            child: ForkWavyChapterBar(
              progress: 0.4,
              accent: Colors.amber,
              isPlaying: true,
              isDragging: false,
              name: null,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.binding.transientCallbackCount,
      0,
      reason: 'a ticker asks for a frame on every screen refresh',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the Home wavy bar does not draw on every frame', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(width: 300, child: ForkSlowWavyProgress(value: 0.4)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });
}
