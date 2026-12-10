import 'dart:async';
import 'dart:io';

import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/fork/cover_cache.dart';
import 'package:absorb/services/fork/fork_settings.dart';
import 'package:absorb/services/fork/library_snapshot.dart';
import 'package:absorb/services/fork/offline_library_cache.dart';
import 'package:absorb/services/fork/offline_library_cache_model.dart';
import 'package:absorb/services/fork/offline_library_cache_store.dart';
import 'package:absorb/services/fork/snapshot_scope.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The runner (`ForkOfflineLibraryCache`) against a temp snapshot folder and
// mock prefs. No test signs in: the signed-in scope is '' (plain keys).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cache = ForkOfflineLibraryCache.instance;
  late Directory root;

  setUp(() {
    final tmp = Directory.systemTemp.createTempSync('fork_offline_runner_');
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

  ForkOfflineCacheHost host() => ForkOfflineCacheHost(
    scope: '',
    // No token: the media proxy isn't started.
    api: BookOrbitApiService(baseUrl: 'https://bookorbit.test', token: ''),
    isCurrent: () => true,
    libraryIds: () => const [],
    listOf: (_) async => null,
  );

  test('overlapping starts run once, and a turn-off waits for it', () async {
    final wifi = Completer<bool>();
    var checks = 0;
    ForkOfflineLibraryCache.wifiCheck = () {
      checks++;
      return wifi.future;
    };
    ForkSettings.cacheLibraryOffline = true;
    final h = host();
    final a = cache.startNow(h);
    final b = cache.startNow(h);
    expect(b, same(a));

    // Turned off while the first start is still at its Wi-Fi check.
    ForkSettings.cacheLibraryOffline = false;
    var off = false;
    final removal = cache.turnOff('').then((_) => off = true);
    await pumpEventQueue();
    expect(off, isFalse);

    wifi.complete(false);
    await a;
    await removal;
    expect(off, isTrue);
    expect(checks, 1);
  });

  test('turning off another account clears its line, not this one', () async {
    SharedPreferences.setMockInitialValues({
      'fork_library_snapshot_root': root.path,
      'forkCacheLibraryOfflineSummary': '4,5,6',
      'other:forkCacheLibraryOfflineSummary': '1,2,3',
    });
    ForkSettings.cacheLibraryOffline = true;
    CoverCache.capacity = 9000;
    const shown = ForkOfflineCacheStatus(done: 4, total: 5, bytes: 6);
    cache.status.value = shown;

    await cache.turnOff('other');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('other:forkCacheLibraryOfflineSummary'), isNull);
    expect(prefs.getString('forkCacheLibraryOfflineSummary'), '4,5,6');
    expect(cache.status.value, shown);
    expect(CoverCache.capacity, 9000);

    ForkSettings.cacheLibraryOffline = false;
    await cache.turnOff('');
    expect(prefs.getString('forkCacheLibraryOfflineSummary'), isNull);
    expect(cache.status.value, const ForkOfflineCacheStatus());
    expect(CoverCache.capacity, forkCoverCacheBase);
  });

  test('saved details are served only while the setting is on', () async {
    final store = ForkOfflineDetailStore.inScopeFolder(
      await ForkLibrarySnapshot.folderFor('acct'),
    );
    expect(store.dir.path, contains(forkSnapshotFolder('acct')));
    await store.writeDetail('1', {'id': '1'});

    // Off (a removal the app was killed in): the files stay unread.
    expect(await cache.read('acct', '1'), isNull);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('acct:forkCacheLibraryOffline', true);
    expect((await cache.read('acct', '1'))?['id'], '1');
    // Another account's setting doesn't count.
    await prefs.setBool('acct:forkCacheLibraryOffline', false);
    await prefs.setBool('forkCacheLibraryOffline', true);
    expect(await cache.read('acct', '1'), isNull);
  });

  test('the cover cache reads its cap live', () {
    final config = ForkCoverConfig(_FakeConfig());
    expect(config.maxNrOfCacheObjects, forkCoverCacheBase);
    CoverCache.capacity = 12345;
    expect(config.maxNrOfCacheObjects, 12345);
    expect(config.cacheKey, 'fake');
  });
}

class _FakeConfig implements Config {
  @override
  String get cacheKey => 'fake';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
