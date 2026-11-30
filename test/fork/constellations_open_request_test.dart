import 'package:absorb/services/fork/constellations_open_request.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 11, 26, 12);

  test('take after ask is true once', () {
    ConstellationsOpenRequest.ask('42', now: t0);
    expect(ConstellationsOpenRequest.take('42', now: t0), isNotNull);
    expect(ConstellationsOpenRequest.take('42', now: t0), isNull);
  });

  test('other file false, and it clears the request', () {
    ConstellationsOpenRequest.ask('42', now: t0);
    expect(ConstellationsOpenRequest.take('43', now: t0), isNull);
    expect(ConstellationsOpenRequest.take('42', now: t0), isNull);
  });

  test('expired after 2 minutes', () {
    ConstellationsOpenRequest.ask('42', now: t0);
    expect(
      ConstellationsOpenRequest.take(
        '42',
        now: t0.add(const Duration(minutes: 2, seconds: 1)),
      ),
      isNull,
    );
    ConstellationsOpenRequest.ask('42', now: t0);
    expect(
      ConstellationsOpenRequest.take(
        '42',
        now: t0.add(const Duration(minutes: 1, seconds: 59)),
      ),
      isNotNull,
    );
  });

  test('clear drops the request', () {
    ConstellationsOpenRequest.ask('42', now: t0);
    ConstellationsOpenRequest.clear();
    expect(ConstellationsOpenRequest.take('42', now: t0), isNull);
  });

  test('a reader opened before the ask leaves it for the new reader', () {
    final oldReader = t0.subtract(const Duration(minutes: 1));
    ConstellationsOpenRequest.ask('42', now: t0);
    ConstellationsOpenRequest.clearFor('42', openedAt: oldReader);
    expect(ConstellationsOpenRequest.take('42', now: t0), isNotNull);
  });

  test('the asked reader closing first drops its request', () {
    ConstellationsOpenRequest.ask('42', now: t0);
    ConstellationsOpenRequest.clearFor('43', openedAt: t0);
    ConstellationsOpenRequest.clearFor('42', openedAt: t0);
    expect(ConstellationsOpenRequest.take('42', now: t0), isNull);
  });

  test('a jump target travels with the request', () {
    const at = GuideQuote(3, 120, 'the wax seal');
    ConstellationsOpenRequest.ask('42', jumpTo: at, now: t0);
    final ask = ConstellationsOpenRequest.take('42', now: t0);
    expect(ask?.jumpTo, same(at));
  });

  test('a plain request has no jump target', () {
    ConstellationsOpenRequest.ask('42', now: t0);
    expect(ConstellationsOpenRequest.take('42', now: t0)?.jumpTo, isNull);
  });

  test('a reader of the book on another file opens the sheet, no jump', () {
    const at = GuideQuote(3, 10, 'the door');
    ConstellationsOpenRequest.ask('42', bookId: '7', jumpTo: at, now: t0);
    final ask = ConstellationsOpenRequest.take('99', bookId: '7', now: t0);
    expect(ask, isNotNull);
    expect(ask!.jumpTo, isNull);
  });

  test('another book on another file takes nothing', () {
    ConstellationsOpenRequest.ask('42', bookId: '7', now: t0);
    expect(ConstellationsOpenRequest.take('99', bookId: '8', now: t0), isNull);
  });

  test('a reader of the book on another file clears its request', () {
    ConstellationsOpenRequest.ask('42', bookId: '7', now: t0);
    ConstellationsOpenRequest.clearFor('99', bookId: '7', openedAt: t0);
    expect(ConstellationsOpenRequest.take('42', bookId: '7', now: t0), isNull);
  });
}
