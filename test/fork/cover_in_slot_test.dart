import 'package:absorb/widgets/fork/shelf_cover_frames.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a card whose title is hidden is named by its cover', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 100,
          child: forkCoverInSlot(1, const SizedBox(width: 60, height: 90), label: 'Diaspora'),
        ),
      ),
    ));
    expect(find.bySemanticsLabel('Diaspora'), findsOneWidget);
    semantics.dispose();
  });

  test('no label leaves the cover unwrapped', () {
    expect(forkCoverInSlot(1, const SizedBox()), isA<AspectRatio>());
    expect(forkCoverInSlot(null, const SizedBox()), isA<SizedBox>());
  });
}
