import 'package:absorb/widgets/fork/still_blur.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

RenderStillBlur _blur(WidgetTester tester) =>
    tester.renderObject<RenderStillBlur>(find.byType(StillBlur));

void main() {
  testWidgets('a cover fading in under the blur is blurred again until it settles',
      (tester) async {
    Widget app(double opacity) => Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 100,
              height: 100,
              child: StillBlur(
                sigma: 10,
                child: AnimatedOpacity(
                  opacity: opacity,
                  duration: const Duration(milliseconds: 300),
                  // Its own layer, so its fade never repaints the blur.
                  child: const RepaintBoundary(
                    child: ColoredBox(color: Color(0xFFFF0000)),
                  ),
                ),
              ),
            ),
          ),
        );
    await tester.pumpWidget(app(0.2));
    await tester.pump();
    final render = _blur(tester);
    final before = render.rasterCount;

    await tester.pumpWidget(app(1));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    final during = render.rasterCount;
    expect(during, greaterThan(before + 5));

    // Settled: the last picture shows the finished fade and no more are taken.
    await tester.pumpAndSettle();
    final settled = render.rasterCount;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(render.rasterCount, settled);
  });

  testWidgets('a repaint boundary under the blur repainting is picked up', (tester) async {
    final color = ValueNotifier(const Color(0xFFFF0000));
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 100,
          height: 100,
          child: StillBlur(
            sigma: 10,
            child: RepaintBoundary(
              child: ValueListenableBuilder<Color>(
                valueListenable: color,
                builder: (_, c, __) => ColoredBox(color: c),
              ),
            ),
          ),
        ),
      ),
    ));
    final render = _blur(tester);
    final before = render.rasterCount;
    color.value = const Color(0xFF00FF00);
    await tester.pump();
    await tester.pump();
    expect(render.rasterCount, before + 1);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(render.rasterCount, before + 1);
  });

  testWidgets('resizing reuses the picture and blurs again once the size settles',
      (tester) async {
    Widget app(double height) => Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 300,
              height: height,
              child: const StillBlur(
                sigma: 10,
                child: ColoredBox(color: Color(0xFF0000FF)),
              ),
            ),
          ),
        );
    await tester.pumpWidget(app(200));
    final render = _blur(tester);
    expect(render.rasterCount, 1);

    for (var i = 1; i <= 10; i++) {
      await tester.pumpWidget(app(200 + i * 30.0), duration: const Duration(milliseconds: 16));
    }
    expect(render.rasterCount, 1);

    await tester.pump(RenderStillBlur.settleDelay);
    await tester.pump();
    expect(render.rasterCount, 2);
    expect(render.size, const Size(300, 500));
    expect(tester.takeException(), isNull);
  });
}
