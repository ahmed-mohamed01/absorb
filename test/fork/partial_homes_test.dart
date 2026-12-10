import 'package:absorb/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ForkConfirmedHomes', confirmedHomes);

  final t0 = DateTime(2026, 12, 9, 12);

  test('a whole-Home fetch that lost a shelf marks the Home partial', () {
    final p = ForkPartialHomes();
    p.mark('lib', const {'limit': '20'}, now: t0);
    expect(p.isPartial('lib', now: t0), isTrue);
    expect(p.isPartial('other', now: t0), isFalse);
  });

  test('a fetch of named shelves does not mark the Home', () {
    final p = ForkPartialHomes();
    p.mark('lib', const {'shelves': 'continue-listening'}, now: t0);
    expect(p.isPartial('lib', now: t0), isFalse);
  });

  test('stays partial while the cached answer can be served again', () {
    final p = ForkPartialHomes();
    p.mark('lib', const {}, now: t0);
    final soon = t0.add(const Duration(seconds: 15));
    expect(p.isPartial('lib', now: soon), isTrue);
    expect(p.isPartial('lib', now: soon), isTrue);
  });

  test('a later fetch is whole again', () {
    final p = ForkPartialHomes();
    p.mark('lib', const {}, now: t0);
    final later = t0.add(ForkPartialHomes.window + const Duration(seconds: 1));
    expect(p.isPartial('lib', now: later), isFalse);
  });
}

void confirmedHomes() {
  final t0 = DateTime(2026, 12, 9, 12);

  test('a whole Dashboard that answered, even empty, is confirmed', () {
    final c = ForkConfirmedHomes();
    c.mark('dashboard', const {'limit': '20'}, now: t0);
    expect(c.isConfirmed('dashboard', now: t0), isTrue);
    expect(c.isConfirmed('lib', now: t0), isFalse);
  });

  test('a fetch of named shelves confirms nothing', () {
    final c = ForkConfirmedHomes();
    c.mark('dashboard', const {'shelves': 'continue-listening'}, now: t0);
    expect(c.isConfirmed('dashboard', now: t0), isFalse);
  });

  test('outlives the request cache, then lapses', () {
    final c = ForkConfirmedHomes();
    c.mark('dashboard', const {}, now: t0);
    final cached = t0.add(const Duration(seconds: 21));
    expect(c.isConfirmed('dashboard', now: cached), isTrue);
    final later = t0.add(
      ForkConfirmedHomes.window + const Duration(seconds: 1),
    );
    expect(c.isConfirmed('dashboard', now: later), isFalse);
  });

  test(
    'a failure after an answer clears it, and so does an account change',
    () {
      final c = ForkConfirmedHomes();
      c.mark('dashboard', const {}, now: t0);
      c.clear('dashboard');
      expect(c.isConfirmed('dashboard', now: t0), isFalse);
      c.mark('dashboard', const {}, now: t0);
      c.clearAll();
      expect(c.isConfirmed('dashboard', now: t0), isFalse);
    },
  );
}
