import 'dart:async';
import 'dart:io';

import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/fork/cover_cache.dart';
import 'package:absorb/services/fork/fork_settings.dart';
import 'package:absorb/services/fork/library_snapshot.dart';
import 'package:absorb/services/fork/offline_library_cache.dart';
import 'package:absorb/services/fork/offline_library_cache_model.dart';
import 'package:absorb/services/fork/offline_library_cache_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// A book's sheet, opened online, offers the detail it fetched to Cache
// Library for offline viewing (`ForkOfflineLibraryCache.offerDetail`). Temp
// snapshot folder and mock prefs; no test signs in, so the signed-in scope
// is '' (plain keys).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cache = ForkOfflineLibraryCache.instance;
  late Directory root;

  setUp(() {
    final tmp = Directory.systemTemp.createTempSync('fork_offline_offer_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    root = Directory('${tmp.path}/library_snapshot')..createSync();
    SharedPreferences.setMockInitialValues({
      'fork_library_snapshot_root': root.path,
    });
    addTearDown(() {
      ForkOfflineLibraryCache.wifiCheck = null;
      ForkSettings.cacheLibraryOffline = false;
      cache.status.value = const ForkOfflineCacheStatus();
      CoverCache.capacity = forkCoverCacheBase;
    });
  });

  Map<String, dynamic> book(String id, {int updatedAt = 10}) => {
    'id': id,
    'updatedAt': updatedAt,
    'bookOrbit': {'coverVersion': 'cv1'},
    'media': {
      'coverPath': '/bookorbit/books/$id/cover',
      'coverAspectRatio': 1.0,
      'metadata': {'title': 'Book $id'},
      'chapters': [
        {'id': 0, 'title': 'One'},
      ],
    },
  };

  Future<ForkOfflineDetailStore> store([String scope = '']) async =>
      ForkOfflineDetailStore.inScopeFolder(
        await ForkLibrarySnapshot.folderFor(scope),
      );

  group('forkOfferedDetail', () {
    test('drops the progress and keeps the rest, chapters included', () {
      final item = {
        ...book('b1'),
        'userMediaProgress': {'currentTime': 12},
      };
      final saved = forkOfferedDetail(item)!;
      expect(saved.containsKey('userMediaProgress'), isFalse);
      expect((saved['media'] as Map)['chapters'], hasLength(1));
      expect((saved['media'] as Map)['coverAspectRatio'], 1.0);
      // The sheet's own item is left alone.
      expect(item.containsKey('userMediaProgress'), isTrue);
    });

    test('nothing for an unsafe id or an item with no media', () {
      expect(forkOfferedDetail({...book('b1'), 'id': '../x'}), isNull);
      expect(forkOfferedDetail({'id': 'b1'}), isNull);
    });
  });

  group('forkOfferedEntry', () {
    const want = ForkCacheWant(
      id: 'b1',
      updatedAt: 20,
      coverVersion: 'cv2',
      hasCover: true,
    );

    test('a new book with a cover: no cover version, so a run fetches it', () {
      final e = forkOfferedEntry(null, want, 100);
      expect(e.updatedAt, 20);
      expect(e.coverVersion, isNull);
      expect(e.detailBytes, 100);
      expect(e.covers, isEmpty);
    });

    test('a new book without a cover is done', () {
      const bare = ForkCacheWant(id: 'b1', updatedAt: 20, coverVersion: 'cv2');
      expect(forkOfferedEntry(null, bare, 100).coverVersion, 'cv2');
    });

    test('covers stay, and a moved cover version keeps the old one', () {
      const old = ForkCacheEntry(
        updatedAt: 10,
        coverVersion: 'cv1',
        detailBytes: 50,
        coverBytes: 900,
        covers: ['k1'],
      );
      final e = forkOfferedEntry(old, want, 100);
      expect(e.updatedAt, 20);
      expect(e.coverVersion, 'cv1');
      expect(e.covers, ['k1']);
      expect(e.coverBytes, 900);
      expect(e.detailBytes, 100);
      final same = forkOfferedEntry(
        old,
        const ForkCacheWant(id: 'b1', updatedAt: 20, coverVersion: 'cv1'),
        100,
      );
      expect(same.coverVersion, 'cv1');
    });

    test('unchanged: same updatedAt and cover version, or still waiting', () {
      expect(forkOfferUnchanged(null, want), isFalse);
      const saved = ForkCacheEntry(updatedAt: 20, coverVersion: 'cv2');
      expect(forkOfferUnchanged(saved, want), isTrue);
      const older = ForkCacheEntry(updatedAt: 10, coverVersion: 'cv2');
      expect(forkOfferUnchanged(older, want), isFalse);
      // A first offer waiting for its run stays as it is.
      final waiting = forkOfferedEntry(null, want, 100);
      expect(forkOfferUnchanged(waiting, want), isTrue);
    });
  });

  test('the setting off writes nothing', () async {
    await cache.offerDetail('', book('b1'));
    final s = await store();
    expect(await s.hasDetail('b1'), isFalse);
    expect((await s.readIndex()).items, isEmpty);
  });

  test('another account writes nothing', () async {
    ForkSettings.cacheLibraryOffline = true;
    await cache.offerDetail('other', book('b1'));
    expect(await (await store('other')).hasDetail('b1'), isFalse);
    expect(await (await store()).hasDetail('b1'), isFalse);
  });

  test('an offered detail is saved, without progress, and indexed', () async {
    ForkSettings.cacheLibraryOffline = true;
    await cache.offerDetail('', {
      ...book('b1'),
      'userMediaProgress': {'currentTime': 12},
    });
    final s = await store();
    final saved = await s.readDetail('b1');
    expect(saved?['id'], 'b1');
    expect(saved!.containsKey('userMediaProgress'), isFalse);
    final index = await s.readIndex();
    final e = index.items['b1']!;
    expect(e.updatedAt, 10);
    expect(e.coverVersion, isNull);
    expect(e.detailBytes, greaterThan(0));
    expect(e.covers, isEmpty);
    expect(index.total, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('forkCacheLibraryOfflineSummary'),
      '1,1,${e.detailBytes}',
    );
    expect(cache.status.value.done, 1);
    // The sheet reads it back offline (the setting as saved in prefs).
    await prefs.setBool('forkCacheLibraryOffline', true);
    expect((await cache.read('', 'b1'))?['id'], 'b1');
  });

  test('a reload with nothing new writes nothing; a newer one does', () async {
    ForkSettings.cacheLibraryOffline = true;
    await cache.offerDetail('', book('b1'));
    final s = await store();
    // Marked, to see whether the next offer writes over it.
    await s.writeDetail('b1', {'id': 'b1', 'mark': true});
    await cache.offerDetail('', book('b1'));
    expect((await s.readDetail('b1'))?['mark'], isTrue);
    // A missing file is written again.
    await s.deleteDetail('b1');
    await cache.offerDetail('', book('b1'));
    expect((await s.readDetail('b1'))?['media'], isNotNull);
    await s.writeDetail('b1', {'id': 'b1', 'mark': true});
    await cache.offerDetail('', book('b1', updatedAt: 11));
    expect((await s.readDetail('b1'))?['mark'], isNull);
    expect((await s.readIndex()).items['b1']!.updatedAt, 11);
  });

  test('a turn-off in progress drops an offer', () async {
    ForkSettings.cacheLibraryOffline = true;
    final removal = cache.turnOff('');
    await cache.offerDetail('', book('b1'));
    await removal;
    final s = await store();
    expect(await s.hasDetail('b1'), isFalse);
    expect((await s.readIndex()).items, isEmpty);
  });

  test(
    'a turn-off waits for an offer already writing, then removes it',
    () async {
      ForkSettings.cacheLibraryOffline = true;
      final offer = cache.offerDetail('', book('b1'));
      ForkSettings.cacheLibraryOffline = false;
      await cache.turnOff('');
      await offer;
      final s = await store();
      expect(await s.hasDetail('b1'), isFalse);
      expect(await s.dir.exists(), isFalse);
    },
  );

  group('with a run', () {
    late Completer<List<dynamic>?> list;
    late bool listed;

    ForkOfflineCacheHost runHost() {
      list = Completer<List<dynamic>?>();
      listed = false;
      return ForkOfflineCacheHost(
        scope: '',
        // No token: the media proxy isn't started, and the test binding
        // answers every request with an error, so fetched books fail.
        api: BookOrbitApiService(baseUrl: 'https://bookorbit.test', token: ''),
        isCurrent: () => true,
        libraryIds: () => const ['lib'],
        listOf: (_) {
          listed = true;
          return list.future;
        },
      );
    }

    /// An index with the daily cover check done, so covers stay out of
    /// the run (the cover cache needs plugins the test has not).
    Future<void> seed(Map<String, ForkCacheEntry> items) async =>
        (await store()).writeIndex(
          ForkCacheIndex(
            items: items,
            coversCheckedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );

    setUp(() {
      ForkSettings.cacheLibraryOffline = true;
      ForkOfflineLibraryCache.wifiCheck = () async => true;
    });

    test('an offer during a run goes into the run\'s index: kept through '
        'its write and not fetched again', () async {
      // Saved by an earlier run, covers included.
      await seed({
        'o1': const ForkCacheEntry(
          updatedAt: 5,
          coverVersion: 'cv1',
          covers: ['k1'],
        ),
      });
      final run = cache.startNow(runHost());
      // The run has read its index and waits on the library list.
      while (!listed) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await cache.offerDetail('', book('o1'));
      // Written at once, under the run's index.
      expect((await (await store()).readIndex()).items['o1']!.updatedAt, 10);

      list.complete([book('b1'), book('o1')]);
      await run;
      final index = await (await store()).readIndex();
      expect(index.items['o1']!.updatedAt, 10);
      expect(index.items['o1']!.covers, ['k1']);
      // b1 was fetched and failed; o1 matched its list entry and was not
      // fetched (a fetch would have failed too).
      expect(index.bookFails.keys, contains('b1'));
      expect(index.bookFails.keys, isNot(contains('o1')));
      expect(index.total, 2);
    });

    test('a book first saved by its sheet is fetched by the next run, for '
        'its covers', () async {
      await seed({});
      await cache.offerDetail('', book('n1'));
      final run = cache.startNow(runHost());
      list.complete([book('n1')]);
      await run;
      // Fetched (and failed here, the test having no server).
      expect((await (await store()).readIndex()).bookFails.keys, ['n1']);
    });
  });
}
