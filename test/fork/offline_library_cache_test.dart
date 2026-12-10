import 'dart:async';
import 'dart:io';

import 'package:absorb/services/fork/library_snapshot.dart';
import 'package:absorb/services/fork/offline_library_cache_model.dart';
import 'package:absorb/services/fork/offline_library_cache_store.dart';
import 'package:absorb/services/fork/snapshot_scope.dart';
import 'package:absorb/widgets/fork/book_detail_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ForkCacheWant want(String id, {int? u, String? cv}) =>
    ForkCacheWant(id: id, updatedAt: u, coverVersion: cv);

void main() {
  group('ids', () {
    test('plain server ids are safe', () {
      expect(forkSafeCacheId('1839'), isTrue);
      expect(forkSafeCacheId('li_abc-DEF'), isTrue);
    });

    test('anything that could leave the folder or clash is refused', () {
      for (final id in [
        '',
        '../index',
        'a/b',
        r'a\b',
        '..',
        'index.json',
        'a b',
        'x' * 65,
        'é',
      ]) {
        expect(forkSafeCacheId(id), isFalse, reason: id);
      }
    });

    test('a list item with an unsafe id is not wanted', () {
      expect(ForkCacheWant.fromListItem({'id': '../x', 'media': {}}), isNull);
      final w = ForkCacheWant.fromListItem({
        'id': '42',
        'updatedAt': 1700,
        'media': {'coverPath': '/c', 'coverAspectRatio': 1},
        'bookOrbit': {'coverVersion': 'audio:a:-'},
      })!;
      expect(w.updatedAt, 1700);
      expect(w.coverVersion, 'audio:a:-');
      expect(w.frame, 1.0);
      expect(w.hasCover, isTrue);
    });
  });

  group('diff', () {
    final saved = {
      'a': const ForkCacheEntry(updatedAt: 1, coverVersion: 'v1'),
      'b': const ForkCacheEntry(updatedAt: 2),
      'gone': const ForkCacheEntry(updatedAt: 3),
    };

    test('new, changed and removed books', () {
      final d = forkOfflineCacheDiff(
        [want('a', u: 1, cv: 'v1'), want('b', u: 5), want('new', u: 9)],
        saved,
        complete: true,
      );
      expect(d.fetch, ['b', 'new']);
      expect(d.remove, ['gone']);
    });

    test('a new cover version is fetched again', () {
      final d = forkOfflineCacheDiff(
        [want('a', u: 1, cv: 'v2'), want('b', u: 2), want('gone', u: 3)],
        saved,
        complete: true,
      );
      expect(d.fetch, ['a']);
      expect(d.remove, isEmpty);
    });

    test('nothing is removed while a library list is missing', () {
      final d = forkOfflineCacheDiff(
        [want('a', u: 1, cv: 'v1')],
        saved,
        complete: false,
      );
      expect(d.remove, isEmpty);
    });

    test('an empty server list removes nothing', () {
      final d = forkOfflineCacheDiff(const [], saved, complete: true);
      expect(d.remove, isEmpty);
      expect(d.held, isTrue);
    });

    group('a list that halves at once', () {
      const hour = 60 * 60 * 1000;
      final many = {
        for (var i = 0; i < 10; i++) 'b$i': const ForkCacheEntry(updatedAt: 1),
      };
      final four = [for (var i = 0; i < 4; i++) want('b$i', u: 1)];

      test('is held however often the app starts within hours', () {
        final first = forkOfflineCacheDiff(
          four,
          many,
          complete: true,
          previousTotal: 10,
          now: 100 * hour,
        );
        expect(first.remove, isEmpty);
        expect(first.held, isTrue);
        expect(first.short, (count: 4, since: 100 * hour));
        // The trusted total stays, so the next start is held too.
        expect(first.trustedTotal, 10);
        final again = forkOfflineCacheDiff(
          four,
          many,
          complete: true,
          previousTotal: first.trustedTotal,
          short: first.short,
          now: 105 * hour,
        );
        expect(again.remove, isEmpty);
        expect(again.held, isTrue);
        expect(again.short, first.short);
      });

      test('is removed once the same count held for six hours', () {
        final later = forkOfflineCacheDiff(
          four,
          many,
          complete: true,
          previousTotal: 10,
          short: (count: 4, since: 100 * hour),
          now: 106 * hour,
        );
        expect(later.remove, hasLength(6));
        expect(later.held, isFalse);
        expect(later.short, isNull);
        expect(later.trustedTotal, 4);
      });

      test('a different short count starts the clock again', () {
        final d = forkOfflineCacheDiff(
          [...four, want('b4', u: 1)],
          many,
          complete: true,
          previousTotal: 12,
          short: (count: 4, since: 100 * hour),
          now: 107 * hour,
        );
        expect(d.remove, isEmpty);
        expect(d.short, (count: 5, since: 107 * hour));
      });

      test('a full list again forgets the short one', () {
        final d = forkOfflineCacheDiff(
          [for (var i = 0; i < 9; i++) want('b$i', u: 1)],
          many,
          complete: true,
          previousTotal: 10,
          short: (count: 4, since: 0),
          now: hour,
        );
        expect(d.remove, ['b9']);
        expect(d.short, isNull);
        expect(d.trustedTotal, 9);
      });

      test('the guard state round-trips through the index', () {
        final index = ForkCacheIndex(
          total: 4,
          trustedTotal: 10,
          short: (count: 4, since: 7),
        );
        final back = ForkCacheIndex.fromJson(index.toJson())!;
        expect(back.trustedTotal, 10);
        expect(back.short, (count: 4, since: 7));
        // An index from before the guard trusts its last total.
        final old = ForkCacheIndex(total: 8).toJson()
          ..remove('trustedTotal')
          ..remove('short');
        expect(ForkCacheIndex.fromJson(old)!.trustedTotal, 8);
        expect(ForkCacheIndex.fromJson(old)!.short, isNull);
      });
    });

    test('unsafe and repeated ids are skipped', () {
      final d = forkOfflineCacheDiff(
        [want('../x'), want('n'), want('n')],
        const {},
        complete: true,
      );
      expect(d.fetch, ['n']);
    });
  });

  group('failed covers', () {
    const day = 24 * 60 * 60 * 1000;
    test('a failed cover is retried once a day', () {
      expect(forkCoverRetryDue(null, 5 * day), isTrue);
      expect(forkCoverRetryDue(5 * day, 5 * day + 1000), isFalse);
      expect(forkCoverRetryDue(5 * day, 6 * day + 1), isTrue);
    });

    test('failures round-trip and old ones are dropped', () {
      final index = ForkCacheIndex(coverFails: {'k1': 10 * day, 'k2': day});
      final back = ForkCacheIndex.fromJson(index.toJson())!;
      expect(back.coverFails, {'k1': 10 * day, 'k2': day});
      back.pruneCoverFails(10 * day + 5);
      expect(back.coverFails, {'k1': 10 * day});
      // An index written before failures were kept still reads.
      final old = index.toJson()..remove('coverFails');
      expect(ForkCacheIndex.fromJson(old)!.coverFails, isEmpty);
    });
  });

  group('failed books', () {
    const hour = 60 * 60 * 1000;

    test('a book that failed once is retried next run, then waits longer', () {
      expect(forkBookRetryWait(1), Duration.zero);
      expect(forkBookRetryWait(2), const Duration(hours: 1));
      expect(forkBookRetryWait(3), const Duration(hours: 2));
      expect(forkBookRetryWait(40), const Duration(hours: 48));
      expect(forkBookRetryDue((at: 0, count: 1), 0), isTrue);
      expect(forkBookRetryDue((at: 0, count: 2), hour - 1), isFalse);
      expect(forkBookRetryDue((at: 0, count: 2), hour), isTrue);
    });

    test('failed books go last, or wait, and repeats are dropped', () {
      final fails = <String, ForkBookFail>{
        'a': (at: 0, count: 1),
        'b': (at: 0, count: 3),
      };
      expect(forkOrderCacheWork(['a', 'b', 'c', 'd', 'c', 'a'], fails, 10), [
        'c',
        'd',
        'a',
      ]);
    });

    test('failures count up, round-trip, and unsafe ids are dropped', () {
      final index = ForkCacheIndex()
        ..noteBookFail('x', 5)
        ..noteBookFail('x', 9);
      expect(index.bookFails['x'], (at: 9, count: 2));
      final json = index.toJson();
      (json['bookFails'] as Map)['../y'] = [1, 1];
      expect(ForkCacheIndex.fromJson(json)!.bookFails, {
        'x': (at: 9, count: 2),
      });
    });

    // Six books that always fail, first in the list, stopped every run
    // before: the books after them were never saved.
    test('broken books at the front never stop the rest', () async {
      final ids = [for (var i = 0; i < 20; i++) 'b$i'];
      bool broken(String id) => ids.indexOf(id) < 6;
      final index = ForkCacheIndex();
      final saved = <String>{};
      for (var run = 0; run < 3; run++) {
        final now = run * 1000;
        final r = await forkRunInBatches<String>(
          forkOrderCacheWork(
            [
              ...ids.where((id) => !saved.contains(id)),
              ...index.bookFails.keys,
            ],
            index.bookFails,
            now,
          ),
          width: 3,
          wait: (_) async {},
          keepGoing: () => true,
          run: (id) async {
            if (broken(id)) {
              index.noteBookFail(id, now);
              return false;
            }
            saved.add(id);
            index.bookFails.remove(id);
            return true;
          },
        );
        if (run == 0) expect(r.end, ForkBatchEnd.failing);
      }
      expect(saved, hasLength(14));
    });
  });

  group('size before encoding', () {
    test('small details stay on this thread, big ones do not', () {
      expect(
        forkJsonLooksBig({
          'id': '1',
          'media': {
            'chapters': [1, 2],
          },
        }, 100 * 1024),
        isFalse,
      );
      expect(
        forkJsonLooksBig({'id': '1', 'pad': 'x' * (200 * 1024)}, 100 * 1024),
        isTrue,
      );
      expect(
        forkJsonLooksBig({
          'chapters': [
            for (var i = 0; i < 5000; i++) {'title': 'Chapter $i', 'start': i},
          ],
        }, 100 * 1024),
        isTrue,
      );
    });
  });

  group('saved details on the sheet', () {
    test('stand in only for nothing, a seed, or saved details', () {
      expect(
        forkSavedDetailMayShow(hasItem: false, seed: false, saved: false),
        isTrue,
      );
      expect(
        forkSavedDetailMayShow(hasItem: true, seed: true, saved: false),
        isTrue,
      );
      expect(
        forkSavedDetailMayShow(hasItem: true, seed: false, saved: true),
        isTrue,
      );
      // The live book stays when a reload fails.
      expect(
        forkSavedDetailMayShow(hasItem: true, seed: false, saved: false),
        isFalse,
      );
    });

    ({bool cutOff, ForkReadButton read, ForkOfflineAudio audio}) b({
      bool offline = true,
      bool saved = false,
      bool bookOrbit = true,
      bool settingOn = true,
      bool readable = true,
      bool onPhone = false,
      bool checked = true,
    }) => forkOfflineButtons(
      offline: offline,
      showingSaved: saved,
      bookOrbit: bookOrbit,
      settingOn: settingOn,
      ebookReadable: readable,
      ebookOnPhone: onPhone,
      cacheChecked: checked,
    );

    test(
      'the Read button waits for the reader cache before saying offline',
      () {
        expect(b(offline: false, checked: false).read, ForkReadButton.read);
        expect(b(onPhone: true, checked: false).read, ForkReadButton.read);
        // Not yet looked for in the reader cache: blank, never "Offline".
        expect(b(checked: false).read, ForkReadButton.checking);
        expect(b().read, ForkReadButton.offline);
        expect(b(offline: false, saved: true).read, ForkReadButton.offline);
      },
    );

    test('Absorb holds blank with Read, so its text never flips', () {
      expect(b(checked: false).audio, ForkOfflineAudio.checking);
      expect(b().audio, ForkOfflineAudio.reconnect);
      expect(b(onPhone: true).audio, ForkOfflineAudio.upstreamEbookOnly);
      expect(
        b(readable: false, checked: false).audio,
        ForkOfflineAudio.reconnect,
      );
    });

    test('Audiobookshelf and the setting off keep upstream buttons', () {
      for (final r in [
        b(bookOrbit: false, checked: false),
        b(settingOn: false, checked: false),
      ]) {
        expect(r.cutOff, isTrue);
        expect(r.read, ForkReadButton.read);
        expect(r.audio, ForkOfflineAudio.upstreamEbookOnly);
      }
      final noEbook = b(bookOrbit: false, readable: false);
      expect(noEbook.audio, ForkOfflineAudio.upstream);
      // Online they play as upstream.
      expect(b(settingOn: false, offline: false).cutOff, isFalse);
      // Saved details shown count as in play whatever the server says.
      expect(b(bookOrbit: false, offline: false, saved: true).cutOff, isTrue);
      expect(
        forkOfflineButtonsInPlay(
          showingSaved: false,
          bookOrbit: true,
          settingOn: false,
        ),
        isFalse,
      );
      expect(
        forkOfflineButtonsInPlay(
          showingSaved: true,
          bookOrbit: false,
          settingOn: false,
        ),
        isTrue,
      );
    });
  });

  test('covers the written index does not list stay owned', () {
    final left = forkCoversStillUnflushed(
      {'a', 'b', 'c'},
      [
        const ForkCacheEntry(covers: ['a']),
        const ForkCacheEntry(covers: ['c', 'z']),
      ],
    );
    // 'b' was stored for a book stopped (gone offline) before its entry.
    expect(left, {'b'});
    expect(forkCoversStillUnflushed({}, const []), isEmpty);
  });

  group('cover slots', () {
    String lib() => 'ebook';
    test('a single cover is fetched once, in its slot', () {
      expect(
        forkOfflineCoverSlots(
          onlySlot: 'audio',
          both: false,
          frame: 0.66,
          listSlot: lib,
        ),
        ['audio'],
      );
    });
    test('two covers are both fetched', () {
      expect(forkOfflineCoverSlots(both: true, frame: 1, listSlot: lib), [
        'audio',
        'ebook',
      ]);
    });
    test('otherwise the frame decides, then the library', () {
      expect(forkOfflineCoverSlots(both: false, frame: 1, listSlot: lib), [
        'audio',
      ]);
      expect(forkOfflineCoverSlots(both: false, frame: 0.66, listSlot: lib), [
        'ebook',
      ]);
      expect(forkOfflineCoverSlots(both: false, listSlot: lib), ['ebook']);
    });
  });

  group('Wi-Fi gate', () {
    test('Wi-Fi or a cable, with or without a VPN', () {
      expect(forkOnWifi(['wifi']), isTrue);
      expect(forkOnWifi(['wifi', 'vpn']), isTrue);
      expect(forkOnWifi(['ethernet']), isTrue);
      expect(forkOnWifi(['mobile']), isFalse);
      expect(forkOnWifi(['mobile', 'vpn']), isFalse);
      expect(forkOnWifi(['vpn']), isFalse);
      expect(forkOnWifi(['none']), isFalse);
    });

    String? blocked({
      bool on = true,
      bool bo = true,
      bool offline = false,
      bool wifi = true,
      bool fg = true,
    }) => forkOfflineCacheBlocked(
      settingOn: on,
      bookOrbitPhone: bo,
      offline: offline,
      wifi: wifi,
      foreground: fg,
    );

    test('runs only when every condition holds', () {
      expect(blocked(), isNull);
      expect(blocked(on: false), 'off');
      expect(blocked(bo: false), 'not BookOrbit');
      expect(blocked(offline: true), 'offline');
      expect(blocked(wifi: false), 'no Wi-Fi');
      expect(blocked(fg: false), 'in the background');
    });

    test('a run stopped offline still writes its index', () {
      // Being offline is not an input: only the run, account and setting.
      expect(
        forkOfflineCacheMayWrite(
          sameRun: true,
          sameScope: true,
          settingOn: true,
        ),
        isTrue,
      );
      expect(
        forkOfflineCacheMayWrite(
          sameRun: false,
          sameScope: true,
          settingOn: true,
        ),
        isFalse,
      );
      expect(
        forkOfflineCacheMayWrite(
          sameRun: true,
          sameScope: false,
          settingOn: true,
        ),
        isFalse,
      );
      expect(
        forkOfflineCacheMayWrite(
          sameRun: true,
          sameScope: true,
          settingOn: false,
        ),
        isFalse,
      );
    });
  });

  group('cover cache cap', () {
    test('as before while off, room for every saved cover while on', () {
      expect(forkCoverCacheCapacity(on: false, books: 0), 3000);
      expect(forkCoverCacheCapacity(on: false, books: 9000), 3000);
      expect(forkCoverCacheCapacity(on: true, books: 0), 3000);
      // Two covers a book at most, with the browsing room kept on top, so a
      // library past 3000 two-cover books no longer evicts its own covers.
      expect(forkCoverCacheCapacity(on: true, books: 4000), 11000);
    });
  });

  group('single flight', () {
    test(
      'overlapping runs share one, and only its own end clears it',
      () async {
        final f = ForkSingleFlight();
        final gate = Completer<void>();
        var bodies = 0;
        Future<void> body() async {
          bodies++;
          await gate.future;
        }

        final a = f.run(body);
        // Set before the body's first await finishes.
        expect(f.current, same(a));
        final b = f.run(body);
        expect(b, same(a));
        expect(bodies, 1);
        gate.complete();
        await a;
        expect(f.current, isNull);
        final c = f.run(() async {});
        expect(c, isNot(same(a)));
        await c;
        expect(f.current, isNull);
      },
    );
  });

  group('batches', () {
    test('three at a time at most, with a pause between batches', () async {
      var running = 0;
      var most = 0;
      final pauses = <Duration>[];
      final r = await forkRunInBatches<int>(
        List.generate(7, (i) => i),
        width: 10,
        pause: const Duration(seconds: 2),
        wait: (d) async => pauses.add(d),
        keepGoing: () => true,
        run: (_) async {
          running++;
          if (running > most) most = running;
          await Future<void>.delayed(Duration.zero);
          running--;
          return true;
        },
      );
      expect(most, 3);
      expect(pauses, List.filled(2, const Duration(seconds: 2)));
      expect(r.done, 7);
      expect(r.end, ForkBatchEnd.done);
    });

    test('stops when told to, between batches', () async {
      var calls = 0;
      final r = await forkRunInBatches<int>(
        List.generate(9, (i) => i),
        width: 2,
        wait: (_) async {},
        keepGoing: () => calls < 4,
        run: (_) async {
          calls++;
          return true;
        },
      );
      expect(calls, 4);
      expect(r.end, ForkBatchEnd.stopped);
    });

    test(
      'gives up after failures in a row, a success resets the count',
      () async {
        var i = 0;
        final r = await forkRunInBatches<int>(
          List.generate(20, (i) => i),
          width: 1,
          maxFailuresInRow: 3,
          wait: (_) async {},
          keepGoing: () => true,
          run: (_) async {
            i++;
            if (i == 3) throw StateError('boom');
            return i < 2 || i == 4;
          },
        );
        // ok, fail, throw, ok, fail, fail, fail -> stop
        expect(i, 7);
        expect(r.done, 2);
        expect(r.end, ForkBatchEnd.failing);
      },
    );
  });

  group('summary', () {
    test('off says what it does', () {
      expect(
        forkOfflineCacheSummary(on: false, phase: ForkCachePhase.idle),
        contains('Wi-Fi only'),
      );
    });

    test('progress and size', () {
      expect(
        forkOfflineCacheSummary(
          on: true,
          phase: ForkCachePhase.idle,
          done: 1200,
          total: 1839,
          bytes: 48 * 1024 * 1024,
        ),
        'Wi-Fi only, 1,200 of 1,839 books, 48 MB',
      );
      expect(
        forkOfflineCacheSummary(
          on: true,
          phase: ForkCachePhase.running,
          done: 1200,
          total: 1839,
          bytes: 48 * 1024 * 1024,
        ),
        'Wi-Fi only, 1,200 of 1,839 books, 48 MB, saving',
      );
      expect(
        forkOfflineCacheSummary(
          on: true,
          phase: ForkCachePhase.idle,
          done: 1839,
          total: 1839,
          bytes: 3 * 1024 * 1024 * 1024 ~/ 2,
        ),
        'Wi-Fi only, 1,839 books, 1.5 GB',
      );
      expect(
        forkOfflineCacheSummary(on: true, phase: ForkCachePhase.waitingForWifi),
        'Waiting for Wi-Fi',
      );
    });

    test('numbers', () {
      expect(forkGroupThousands(0), '0');
      expect(forkGroupThousands(999), '999');
      expect(forkGroupThousands(1839), '1,839');
      expect(forkGroupThousands(1234567), '1,234,567');
      expect(forkShortSize(2048), '2 KB');
    });
  });

  group('store', () {
    late Directory tmp;
    late ForkOfflineDetailStore store;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('fork_offline_cache_');
      store = ForkOfflineDetailStore.inScopeFolder(tmp);
    });

    tearDown(() => tmp.deleteSync(recursive: true));

    test('writes and reads a detail, leaving no temp file', () async {
      final bytes = await store.writeDetail('7', {
        'id': '7',
        'media': {
          'chapters': [1, 2],
        },
      });
      expect(bytes, greaterThan(0));
      final back = await store.readDetail('7');
      expect(back?['media'], {
        'chapters': [1, 2],
      });
      expect(
        store.dir.listSync().where((e) => e.path.endsWith('.tmp')),
        isEmpty,
      );
    });

    test('a big detail goes through another isolate both ways', () async {
      final big = {'id': '8', 'pad': 'x' * (200 * 1024)};
      await store.writeDetail('8', big);
      expect((await store.readDetail('8'))?['pad'], big['pad']);
    });

    test('unsafe ids never touch the disk', () async {
      expect(
        () => store.writeDetail('../evil', {'id': '../evil'}),
        throwsArgumentError,
      );
      expect(await store.readDetail('../index'), isNull);
      expect(File('${tmp.path}/evil.json').existsSync(), isFalse);
    });

    test('a file holding another book is not served', () async {
      await store.writeDetail('9', {'id': '10'});
      expect(await store.readDetail('9'), isNull);
    });

    test('the index round-trips', () async {
      final index = ForkCacheIndex(total: 3, coversCheckedAt: 5)
        ..items['1'] = const ForkCacheEntry(
          updatedAt: 1,
          coverVersion: 'v',
          detailBytes: 10,
          coverBytes: 4,
          covers: ['k1'],
        );
      await store.writeIndex(index);
      final back = await store.readIndex();
      expect(back.total, 3);
      expect(back.coversCheckedAt, 5);
      expect(back.items['1']?.covers, ['k1']);
      expect(back.bytes, 14);
    });

    test('an unreadable index reads as empty', () async {
      store.dir.createSync(recursive: true);
      File('${store.dir.path}/index.json').writeAsStringSync('{not json');
      expect((await store.readIndex()).items, isEmpty);
    });

    test('turning off deletes everything and hands back own covers', () async {
      await store.writeDetail('1', {'id': '1'});
      await store.writeIndex(
        ForkCacheIndex()
          ..items['1'] = const ForkCacheEntry(covers: ['k1', 'k2'])
          ..items['2'] = const ForkCacheEntry(),
      );
      expect(await store.deleteAll(), ['k1', 'k2']);
      expect(store.dir.existsSync(), isFalse);
      expect(await store.readDetail('1'), isNull);
    });

    test('a removal killed half way leaves no index behind', () async {
      await store.writeDetail('1', {'id': '1'});
      await store.writeIndex(
        ForkCacheIndex()..items['1'] = const ForkCacheEntry(covers: ['k1']),
      );
      // A folder that can't be emptied stops the removal part way.
      final locked = Directory('${store.dir.path}/locked')..createSync();
      File('${locked.path}/x').writeAsStringSync('x');
      Process.runSync('chmod', ['555', locked.path]);
      addTearDown(() => Process.runSync('chmod', ['755', locked.path]));
      expect(await store.deleteAll(), ['k1']);
      expect(File('${store.dir.path}/index.json').existsSync(), isFalse);
      expect((await store.readIndex()).items, isEmpty);
    });

    test('a removed book is deleted alone', () async {
      await store.writeDetail('1', {'id': '1'});
      await store.writeDetail('2', {'id': '2'});
      await store.deleteDetail('1');
      expect(await store.hasDetail('1'), isFalse);
      expect(await store.hasDetail('2'), isTrue);
    });
  });

  test('pruning a removed account takes its details and own covers', () async {
    final tmp = Directory.systemTemp.createTempSync('fork_offline_prune_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = Directory('${tmp.path}/library_snapshot')..createSync();
    final kept = Directory('${root.path}/${forkSnapshotFolder('keep')}');
    final gone = Directory('${root.path}/${forkSnapshotFolder('gone')}');
    for (final (dir, key) in [(kept, 'kept'), (gone, 'gone')]) {
      final s = ForkOfflineDetailStore.inScopeFolder(dir);
      await s.writeDetail('1', {'id': '1'});
      await s.writeIndex(
        ForkCacheIndex()..items['1'] = ForkCacheEntry(covers: [key]),
      );
    }
    SharedPreferences.setMockInitialValues({
      'fork_library_snapshot_root': root.path,
    });
    final removed = <String>[];
    ForkLibrarySnapshot.removeCover = (k) async => removed.add(k);
    addTearDown(() => ForkLibrarySnapshot.removeCover = null);
    await ForkLibrarySnapshot.prune(['keep']);
    expect(gone.existsSync(), isFalse);
    expect(kept.existsSync(), isTrue);
    expect(removed, ['gone']);
  });
}
