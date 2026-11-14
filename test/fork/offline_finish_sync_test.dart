import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/progress_sync_service.dart';
import 'package:absorb/services/scoped_prefs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers the flush's reads with nothing and records its progress pushes.
class _RecordingApi extends ApiService {
  _RecordingApi() : super(baseUrl: 'https://abs.test', token: 't');

  final pushes = <({String itemId, double currentTime, bool? isFinished})>[];

  @override
  Future<Map<String, dynamic>?> getItemProgress(String itemId) async => null;

  @override
  Future<Map<String, dynamic>?> getLibraryItem(String itemId, {bool expanded = false}) async => null;

  @override
  Future<bool> updateProgress(
    String itemId, {
    required double currentTime,
    required double duration,
    bool? isFinished,
  }) async {
    pushes.add((itemId: itemId, currentTime: currentTime, isFinished: isFinished));
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('an ebook finished offline reaches the server on the next flush', () async {
    final api = _RecordingApi();
    final sync = ProgressSyncService();
    // A plain EPUB has no audio, so its duration and queued position are 0.
    await sync.saveFinishedOffline('epub-1', 0);

    await sync.flushPendingSync(api: api);

    expect(api.pushes, hasLength(1));
    expect(api.pushes.single.itemId, 'epub-1');
    expect(api.pushes.single.isFinished, isTrue);
    expect(await ScopedPrefs.getStringList('pending_syncs'), isNot(contains('epub-1')));
  });

  test('an empty entry that is not a finish is still dropped without a push', () async {
    final api = _RecordingApi();
    final sync = ProgressSyncService();
    await sync.saveLocal(itemId: 'book-1', currentTime: 0, duration: 3600, speed: 1.0);

    await sync.flushPendingSync(api: api);

    expect(api.pushes, isEmpty);
    expect(await ScopedPrefs.getStringList('pending_syncs'), isNot(contains('book-1')));
  });
}
