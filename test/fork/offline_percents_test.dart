import 'package:absorb/services/fork/offline_percents.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // BookOrbit's progress entry for a book it gives no position for: its
  // reading percent as the plain percent (`BookOrbitMapper.cardProgress`).
  Map<String, dynamic> card(double p, {bool finished = false}) => {
    'libraryItemId': 'x',
    'progress': p,
    'currentTime': 0,
    'isFinished': finished,
    'positionUnknown': true,
  };

  group('forkPlainPercents', () {
    test('keeps the percent and finished flag of entries with no position', () {
      final saved = forkPlainPercents({
        '4613': card(0.05),
        'done': card(1, finished: true),
        'audio': {'progress': 0.4, 'currentTime': 100},
        'unread': card(0),
      });
      expect(saved, {
        '4613': {'p': 0.05, 'f': false},
        'done': {'p': 1.0, 'f': true},
      });
    });
  });

  test('percents put back from the phone are never saved again', () {
    final map = <String, Map<String, dynamic>>{};
    forkOverlayPlainPercents(map, {
      'old': {'p': 0.4, 'f': false},
    }, const {});
    expect(forkPlainPercents(map), isEmpty);
  });

  group('forkHoldSpotsSave', () {
    test('an online start with only a queued place is held', () {
      // The map holds one queued ebook place and no server list yet:
      // saving now would write the other books' places away.
      expect(
        forkHoldSpotsSave(
          bookOrbit: true,
          savedCopyLoaded: false,
          serverListApplied: false,
        ),
        isTrue,
      );
    });

    test('the server list applied this load lifts the hold', () {
      expect(
        forkHoldSpotsSave(
          bookOrbit: true,
          savedCopyLoaded: false,
          serverListApplied: true,
        ),
        isFalse,
      );
    });

    test('an offline start that put the saved copy back is not held', () {
      expect(
        forkHoldSpotsSave(
          bookOrbit: true,
          savedCopyLoaded: true,
          serverListApplied: false,
        ),
        isFalse,
      );
    });

    test('Audiobookshelf is never held', () {
      expect(
        forkHoldSpotsSave(
          bookOrbit: false,
          savedCopyLoaded: false,
          serverListApplied: false,
        ),
        isFalse,
      );
    });

    test('resetting the only book after the server list is saved', () {
      // The server list arrived, then its one entry was reset: the empty
      // map is real and must clear the saved place. Nothing in the
      // decision looks at the map, so emptiness can't hold it, and a token
      // refresh (a new service instance) doesn't bring the hold back.
      expect(
        forkHoldSpotsSave(
          bookOrbit: true,
          savedCopyLoaded: false,
          serverListApplied: true,
        ),
        isFalse,
      );
    });
  });

  group('forkDropOverlaid', () {
    test('a restored percent gives way to the page read on the phone', () {
      final map = <String, Map<String, dynamic>>{};
      forkOverlayPlainPercents(map, {
        'b': {'p': 0.4, 'f': true},
      }, const {});
      final mp = Map<String, dynamic>.from(map['b']!);
      forkDropOverlaid(mp);
      expect(mp.containsKey('progress'), isFalse);
      expect(mp.containsKey('currentTime'), isFalse);
      expect(mp.containsKey('positionUnknown'), isFalse);
      expect(mp.containsKey(forkOverlaidKey), isFalse);
      expect(mp['libraryItemId'], 'b');
      expect(mp['isFinished'], true);
    });

    test('server entries are left untouched', () {
      final server = card(0.4);
      final mp = Map<String, dynamic>.from(server);
      forkDropOverlaid(mp);
      expect(mp, server);
      final audio = <String, dynamic>{'progress': 0.3, 'currentTime': 50};
      forkDropOverlaid(audio);
      expect(audio, {'progress': 0.3, 'currentTime': 50});
    });
  });

  group('forkOverlayPlainPercents', () {
    test('an offline start shows an ebook-only book at its last percent', () {
      final map = <String, Map<String, dynamic>>{};
      final changed = forkOverlayPlainPercents(map, {
        '4613': {'p': 0.05, 'f': false},
      }, const {});
      expect(changed, isTrue);
      expect(map['4613']!['progress'], 0.05);
      expect(map['4613']!['isFinished'], false);
      expect(map['4613']!['positionUnknown'], true);
    });

    test('never replaces what the phone already knows', () {
      final map = <String, Map<String, dynamic>>{
        'a': {'progress': 0.3, 'currentTime': 50},
        'b': {'isFinished': true},
        'c': {'ebookLocation': 'cfi', 'ebookProgress': 0.2},
      };
      final changed = forkOverlayPlainPercents(map, {
        'a': {'p': 0.9, 'f': false},
        'b': {'p': 0.1, 'f': false},
        'c': {'p': 0.6, 'f': false},
      }, const {});
      expect(map['a'], {'progress': 0.3, 'currentTime': 50});
      expect(map['b'], {'isFinished': true});
      // A place read on the phone is newer than the server's last
      // percent: the plain percent would hide it (`getProgress` reads
      // `progress` first), so it is left out.
      expect(map['c'], {'ebookLocation': 'cfi', 'ebookProgress': 0.2});
      expect(changed, isFalse);
    });

    test('a book with an ebook place queued offline is left to it', () {
      final map = <String, Map<String, dynamic>>{};
      final changed = forkOverlayPlainPercents(
        map,
        {
          'q': {'p': 0.4, 'f': false},
          'k': {'p': 0.2, 'f': false},
        },
        const {},
        skip: {'q'},
      );
      expect(map.keys, ['k']);
      expect(changed, isTrue);
    });

    test('a book reset on the phone stays reset', () {
      final map = <String, Map<String, dynamic>>{};
      forkOverlayPlainPercents(
        map,
        {
          'r': {'p': 0.5, 'f': true},
        },
        {'r'},
      );
      expect(map, isEmpty);
    });

    test('odd saved values are skipped', () {
      final map = <String, Map<String, dynamic>>{};
      final changed = forkOverlayPlainPercents(map, {
        'a': 'x',
        'b': {'p': 'x'},
        'c': {'p': 7, 'f': false},
      }, const {});
      expect(map.keys, ['c']);
      expect(map['c']!['progress'], 1.0);
      expect(changed, isTrue);
    });
  });
  group('forkHasOverlaid', () {
    test('false for an empty map and for server entries only', () {
      expect(forkHasOverlaid({}), isFalse);
      expect(
        forkHasOverlaid({
          'a': card(0.4),
          'b': {'progress': 0.2},
        }),
        isFalse,
      );
    });

    test('true while any restored percent is still in the map', () {
      final map = <String, Map<String, dynamic>>{'a': card(0.4)};
      forkOverlayPlainPercents(map, {
        'b': {'p': 0.3, 'f': false},
      }, {});
      expect(forkHasOverlaid(map), isTrue);
    });

    test('false once the phone reading dropped the restored percent', () {
      final map = <String, Map<String, dynamic>>{};
      forkOverlayPlainPercents(map, {
        'b': {'p': 0.3, 'f': false},
      }, {});
      forkDropOverlaid(map['b']!);
      expect(forkHasOverlaid(map), isFalse);
    });
  });

  group('provisional percents at an online start', () {
    final table = forkProvisionalTable(
      {
        'read': {'loc': 'epubcfi(/6/4)', 'prog': 0.08},
        'both': {'loc': 'epubcfi(/6/2)', 'prog': 0.03},
        'unread': {'loc': null, 'prog': 0},
        'bad': 'x',
      },
      {
        'plain': {'p': 0.04, 'f': false},
        'both': {'p': 0.5, 'f': false},
        'done': {'p': 1.0, 'f': true},
      },
    );

    double? look(
      String id, {
      bool ebook = false,
      bool applied = false,
      Set<String> reset = const {},
    }) => forkProvisionalPercent(
      table,
      id,
      reset: reset,
      applied: applied,
      ebook: ebook,
    );

    test('builds from both saved files, leaving out nothing-read and junk', () {
      expect(table.keys.toSet(), {'read', 'both', 'plain', 'done'});
      expect(forkProvisionalTable(null, 'junk'), isEmpty);
    });

    test(
      'shows the saved percent as getProgress and getEbookProgress would',
      () {
        expect(look('read'), 0.08);
        expect(look('plain'), 0.04);
        expect(look('both'), 0.5);
        expect(look('done'), 1.0);
        expect(look('read', ebook: true), 0.08);
        expect(look('both', ebook: true), 0.03);
        // A plain percent is not an ebook place.
        expect(look('plain', ebook: true), isNull);
        expect(look('missing'), isNull);
      },
    );

    test('never once the map is filled this load', () {
      expect(look('read', applied: true), isNull);
      expect(look('read', ebook: true, applied: true), isNull);
    });

    test('a reset book stays at 0', () {
      expect(look('read', reset: {'read'}), isNull);
      expect(look('read', ebook: true, reset: {'read'}), isNull);
    });

    test('no table, nothing shown', () {
      expect(
        forkProvisionalPercent(null, 'read', reset: const {}, applied: false),
        isNull,
      );
    });
  });
}
