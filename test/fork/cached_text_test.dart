import 'package:absorb/widgets/fork/cached_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {double width = 120, double scale = 1}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Center(
          child: SizedBox(
            width: width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [child],
            ),
          ),
        ),
      ),
    );

void main() {
  const style = TextStyle(fontSize: 11, fontWeight: FontWeight.w600);

  for (final text in ['Dune', 'A title far too long to fit on one line here']) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('lays "$text" out like Text at ${scale}x', (tester) async {
        await tester.pumpWidget(_host(
            Text(text, key: const Key('t'), maxLines: 1,
                overflow: TextOverflow.ellipsis, style: style),
            scale: scale));
        final expected = tester.getSize(find.byKey(const Key('t')));

        await tester.pumpWidget(_host(
            CachedLineText(text, key: const Key('c'), style: style),
            scale: scale));
        expect(tester.getSize(find.byKey(const Key('c'))), expected);
      });
    }
  }

  testWidgets('reads its text to screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(const CachedLineText('Dune', style: style)));
    expect(find.bySemanticsLabel('Dune'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a cached icon takes the square an Icon does', (tester) async {
    await tester.pumpWidget(_host(const Icon(Icons.menu_book_rounded,
        key: Key('i'), size: 11, color: Colors.white)));
    final expected = tester.getSize(find.byKey(const Key('i')));
    await tester.pumpWidget(_host(const CachedIcon(Icons.menu_book_rounded,
        key: Key('c'), size: 11, color: Colors.white)));
    expect(tester.getSize(find.byKey(const Key('c'))), expected);
  });

  testWidgets('a style change lays the text out again', (tester) async {
    await tester.pumpWidget(_host(const CachedLineText('Dune',
        key: Key('c'), style: TextStyle(fontSize: 11))));
    final small = tester.getSize(find.byKey(const Key('c')));
    await tester.pumpWidget(_host(const CachedLineText('Dune',
        key: Key('c'), style: TextStyle(fontSize: 22))));
    expect(tester.getSize(find.byKey(const Key('c'))).height,
        greaterThan(small.height));
  });
}
