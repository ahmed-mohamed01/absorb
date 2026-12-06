// Fork-owned: one book file's Reading Guide state on its book page. It shows
// the last status it saw at once (kept in memory for the session and in
// SharedPreferences), follows a build by asking again (5 s doubling to 60 s
// while queued or running, 60 s while paused, never once it failed), only
// while the page shows it and the Library is online, and asks at once when a
// story_guide_ready or story_guide_failed notification names this book.
// See FORK_NOTES.md.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api_service.dart';
import '../bookorbit_notification_socket.dart';
import '../server_notifications.dart';
import 'reading_guide_status.dart';
import 'story_guide_socket.dart';
import 'story_guide_store.dart';

typedef ReadingGuideCall = Future<StoryGuideReply> Function(int bookId);
typedef ReadingGuideStatusCall =
    Future<StoryGuideReply> Function(int bookId, {String? etag});
typedef ReadingGuideDeleteCall =
    Future<StoryGuideReply> Function(int bookId, {required bool keepFixes});
typedef ReadingGuideTimer = Timer Function(Duration delay, void Function() run);

// New text stays plain until upstream takes it (FORK_NOTES rule 4).
const _kStartFailed = "Couldn't start the Reading Guide build.";
const _kRetryFailed = "Couldn't restart the Reading Guide build.";
const _kCancelFailed = "Couldn't stop the Reading Guide build.";
const _kUpdateFailed = "Couldn't start the Reading Guide update.";
const _kDeleteFailed = "Couldn't delete the Reading Guide.";
const _kNoPermission = 'You can no longer build Reading Guides.';
const _kRefused = "The server didn't start the build.";

const _firstDelay = Duration(seconds: 5);
const _maxDelay = Duration(seconds: 60);
const _checkingDelay = Duration(seconds: 3);
const _cachePrefix = 'fork_reading_guide_v1:';

class ReadingGuideController extends ChangeNotifier {
  ReadingGuideController({
    required this.bookId,
    this.fileId,
    required String cacheKey,
    required Future<bool?> Function() available,
    required ReadingGuideStatusCall status,
    required ReadingGuideCall start,
    required ReadingGuideCall retry,
    required ReadingGuideCall cancel,
    required Stream<ServerNotification> notifications,
    ReadingGuideCall? update,
    ReadingGuideCall? rebuild,
    ReadingGuideDeleteCall? remove,
    ReadingGuideTimer? timer,
    Stream<StoryGuideEvent> Function()? watch,
    Future<bool> Function()? liveAvailable,
    Future<void> Function()? refreshContent,
    this.contentChanges,
  }) : _cacheKey = '$_cachePrefix$cacheKey',
       _watch = watch,
       _liveAvailable = liveAvailable,
       _refreshContent = refreshContent,
       _update = update,
       _rebuild = rebuild,
       _remove = remove,
       _available = available,
       _statusCall = status,
       _start = start,
       _retry = retry,
       _cancel = cancel,
       _timer = timer ?? Timer.new {
    final seen = _memory[_cacheKey];
    if (seen != null) {
      _status = ReadingGuideStatus.fromJson(seen.json);
      _etag = seen.etag;
    }
    _notes = notifications.listen(_onNotification);
  }

  /// [fileId] is the ebook file the page opens (its `ino`): guides are per
  /// file, and the server's own pick can be another edition.
  factory ReadingGuideController.forApi(
    BookOrbitApiService api,
    int bookId,
    int fileId,
    String serverKey,
  ) {
    late final ReadingGuideController controller;
    controller = ReadingGuideController(
      bookId: bookId,
      fileId: fileId,
      cacheKey: '$serverKey:$bookId:$fileId',
      available: api.storyGuidesAvailable,
      status: (id, {String? etag}) =>
          api.storyGuideStatus(id, fileId, etag: etag),
      start: (id) => api.startStoryGuide(id, fileId),
      retry: (id) => api.retryStoryGuide(id, fileId),
      cancel: (id) => api.cancelStoryGuide(id, fileId),
      update: (id) => api.startStoryGuide(id, fileId, kind: 'update'),
      rebuild: (id) => api.startStoryGuide(id, fileId, kind: 'rebuild'),
      remove: (id, {required bool keepFixes}) => api.deleteStoryGuide(
        id,
        fileId,
        keepFixes: keepFixes,
        copiesSupported:
            controller._liveSupported ||
            controller.status?.copies != null ||
            controller.status?.origin == GuideOrigin.copy,
      ),
      notifications: BookOrbitNotificationSocket.instance.incoming,
      watch: () => watchStoryGuide(api, bookId),
      liveAvailable: api.supportsStoryGuideCopies,
      contentChanges: StoryGuideStore.shared.contentChanges(
        serverKey,
        '$fileId',
      ),
      refreshContent: () => StoryGuideStore.shared
          .watch(api, serverKey, '$fileId', bookId: bookId, recheck: true)
          .drain<void>(),
    );
    return controller;
  }

  // The last status per book file this session, so a reopened page has its
  // card on the first frame instead of after a disk read.
  static final _memory = <String, ({Map json, String? etag})>{};

  @visibleForTesting
  static void forgetAll() => _memory.clear();

  final int bookId;
  final Stream<void>? contentChanges;

  /// The ebook file; null matches notifications for any file of the book.
  final int? fileId;
  final String _cacheKey;
  final Future<bool?> Function() _available;
  final ReadingGuideStatusCall _statusCall;
  final ReadingGuideCall _start;
  final ReadingGuideCall _retry;
  final ReadingGuideCall _cancel;
  final ReadingGuideCall? _update;
  final ReadingGuideCall? _rebuild;
  final ReadingGuideDeleteCall? _remove;
  final ReadingGuideTimer _timer;
  final Stream<StoryGuideEvent> Function()? _watch;
  final Future<bool> Function()? _liveAvailable;
  bool _liveSupported = false;
  final Future<void> Function()? _refreshContent;
  StreamSubscription<StoryGuideEvent>? _live;
  Timer? _liveDebounce;
  bool _contentDirty = false;
  late final StreamSubscription<ServerNotification> _notes;

  ReadingGuideStatus? _status;
  String? _etag;
  bool? _known;
  bool _loading = false;
  bool _busy = false;
  bool _statusVerified = false;
  bool _checkingAction = false;
  bool _visible = true;
  bool _online = true;
  bool _disposed = false;
  String? _error;
  Duration _delay = _firstDelay;
  Duration _checkDelay = _checkingDelay;
  // Bumped by every request; a reply whose number is no longer the latest
  // came from before a newer answer and is dropped.
  int _seq = 0;
  Timer? _poll;

  bool get _enabled => _known == true;

  ReadingGuideStatus? get status => _status;
  bool get busy => _busy;

  /// Cached status can paint the card before it can authorize any action.
  bool get canAct =>
      !_disposed && _enabled && _online && !_busy && _statusVerified;

  /// A confirmation can only use a status that the server just validated.
  Future<ReadingGuideStatus?> checkActionTarget() async {
    if (!canAct || _checkingAction) return null;
    _checkingAction = true;
    try {
      return await _fetch(actionCheck: true) && canAct ? _status : null;
    } finally {
      _checkingAction = false;
    }
  }

  /// The last action's failure, for a toast; reading it clears it.
  String? takeError() {
    final e = _error;
    _error = null;
    return e;
  }

  set visible(bool value) {
    if (value == _visible) return;
    _visible = value;
    _syncLive();
    if (value) {
      _wake();
    } else {
      _stopPoll();
    }
  }

  /// The Library's connection: offline sends nothing and keeps what shows.
  set online(bool value) {
    if (value == _online) return;
    _online = value;
    _syncLive();
    if (!value) {
      _stopPoll();
    } else if (_known == null) {
      if (_loading) unawaited(_resolve());
    } else {
      _wake();
    }
  }

  /// Starts [load] the first time; later calls do nothing.
  void ensureLoaded() {
    if (_loading) return;
    unawaited(load());
  }

  Future<void> load() async {
    _loading = true;
    if (!_memory.containsKey(_cacheKey)) {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      final raw = prefs.getString(_cacheKey);
      if (raw != null) {
        try {
          final saved = jsonDecode(raw);
          if (saved is Map) {
            final json = saved['json'];
            final status = ReadingGuideStatus.fromJson(json);
            if (status != null && json is Map) {
              final tag = saved['etag'];
              _status = status;
              _etag = tag is String ? tag : null;
              _memory[_cacheKey] = (json: json, etag: _etag);
              notifyListeners();
            }
          }
        } on FormatException {
          // A bad copy is only a missed head start.
        }
      }
    }
    await _resolve();
  }

  /// Asks whether the server has story guides. Unknown (offline, timed out)
  /// keeps what shows and is asked again when the Library comes online.
  Future<void> _resolve() async {
    if (!_online || _disposed) return;
    final available = await _available();
    if (_disposed || _known != null) return;
    if (available == null) return;
    _known = available;
    if (!available) {
      if (_status != null) {
        _status = null;
        notifyListeners();
      }
      return;
    }
    _liveSupported = _watch != null && (await _liveAvailable?.call() ?? true);
    if (_disposed) return;
    await _fetch();
  }

  void _syncLive() {
    if (_liveSupported && _online && _visible && !_disposed) {
      _live ??= _watch?.call().listen(_onLiveEvent);
      return;
    }
    _liveDebounce?.cancel();
    _liveDebounce = null;
    unawaited(_live?.cancel());
    _live = null;
  }

  void _onLiveEvent(StoryGuideEvent event) {
    if (!_visible || !_online || _disposed) return;
    if (event == StoryGuideEvent.changed) {
      _contentDirty = true;
    } else if (_status?.job?.state != GuideJobState.queued) {
      return;
    }
    if (_busy || _liveDebounce != null) return;
    _liveDebounce = Timer(const Duration(milliseconds: 150), () {
      _liveDebounce = null;
      if (!_busy) unawaited(_fetch());
    });
  }

  Future<void> build() => _act(_start, _kStartFailed, building: true);
  Future<void> retry() => _status?.job?.waitingForQuota == true
      ? Future<void>.value()
      : _act(_retry, _kRetryFailed);
  Future<void> cancel() => _act(_cancel, _kCancelFailed);

  Future<void> update() async {
    final call = _update;
    if (call != null) await _act(call, _kUpdateFailed, building: true);
  }

  Future<void> rebuild() async {
    final call = _rebuild;
    if (call != null) await _act(call, _kStartFailed, building: true);
  }

  Future<void> delete({required bool keepFixes}) async {
    final call = _remove;
    if (call == null) return;
    await _act((id) => call(id, keepFixes: keepFixes), _kDeleteFailed);
  }

  Future<void> _act(
    ReadingGuideCall call,
    String failed, {
    bool building = false,
  }) async {
    if (!canAct) return;
    final hadGuide = _status?.hasGuide == true;
    _busy = true;
    _seq++;
    notifyListeners();
    final reply = await call(bookId);
    if (_disposed) return;
    _seq++;
    _delay = _firstDelay;
    final json = reply.json;
    if (reply.code == 403) {
      _error = _kNoPermission;
      await _fetch(fresh: true);
      if (_disposed) return;
      _busy = false;
      notifyListeners();
      return;
    }
    _busy = false;
    final ok = reply.code == 200 || reply.code == 202 || reply.code == 409;
    final parsed = ok && json is Map ? ReadingGuideStatus.fromJson(json) : null;
    if (parsed != null) {
      _adopt(json as Map, null);
      if (hadGuide && !parsed.hasGuide) _contentDirty = true;
      if (building && parsed.job == null) _error = _kRefused;
    } else if (!ok) {
      _error = failed;
    }
    notifyListeners();
    // The POST may have landed though its answer didn't: ask.
    if (parsed == null || _contentDirty) {
      await _fetch();
    } else {
      _schedule();
    }
  }

  Future<bool> _fetch({
    bool fresh = false,
    bool actionCheck = false,
    bool pollContent = false,
  }) async {
    if (_checkingAction && !actionCheck) return false;
    _stopPoll();
    if (!_online || _disposed) return false;
    final previous = _status;
    final previousTag = _etag;
    final refreshRequested =
        _contentDirty || (pollContent && previous?.hasGuide == true);
    _contentDirty = false;
    if (refreshRequested) _refreshGuide();
    final seq = ++_seq;
    final reply = await _statusCall(bookId, etag: fresh ? null : previousTag);
    if (_disposed || seq != _seq) return false;
    final json = reply.json;
    final matchesFile =
        fileId == null ||
        json is! Map ||
        !json.containsKey('fileId') ||
        json['fileId'] == fileId;
    final parsed = reply.code == 200 && matchesFile
        ? ReadingGuideStatus.fromJson(json)
        : null;
    final reached =
        parsed != null ||
        (reply.code == 304 &&
            previous != null &&
            previousTag != null &&
            !fresh);
    final wasVerified = _statusVerified;
    _statusVerified = reached;
    if (parsed != null) _adopt(json as Map, reply.etag);
    if (parsed != null || wasVerified != reached) notifyListeners();

    final changed =
        parsed != null &&
        (reply.etag != previousTag ||
            (reply.etag == null &&
                (parsed.hasGuide, parsed.builtAt, parsed.origin) !=
                    (previous?.hasGuide, previous?.builtAt, previous?.origin)));
    if (!refreshRequested &&
        changed &&
        (previous?.hasGuide == true || _status?.hasGuide == true)) {
      _refreshGuide();
    }
    _syncLive();
    _schedule();
    return reached;
  }

  void _refreshGuide() {
    final refresh = _refreshContent;
    if (refresh != null) unawaited(refresh().catchError((Object _) {}));
  }

  void _adopt(Map json, String? etag) {
    _status = ReadingGuideStatus.fromJson(json);
    _etag = etag;
    _memory[_cacheKey] = (json: json, etag: etag);
    unawaited(_save(json, etag));
  }

  Future<void> _save(Map json, String? etag) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode({'etag': etag, 'json': json}));
  }

  void _stopPoll() {
    _poll?.cancel();
    _poll = null;
  }

  static Duration _doubled(Duration d) =>
      Duration(seconds: math.min(d.inSeconds * 2, _maxDelay.inSeconds));

  /// Back on screen or online: ask now if something is moving, else wait.
  void _wake() {
    if (!_enabled || !_online || !_visible) return;
    final s = _status;
    final moving =
        s == null ||
        s.buildReason == 'checking' ||
        (s.job != null && s.job!.state != GuideJobState.failed);
    if (moving || _liveSupported || !_statusVerified || _contentDirty) {
      unawaited(_fetch());
    } else {
      _schedule();
    }
  }

  void _schedule() {
    _stopPoll();
    if (_disposed || !_visible || !_enabled || !_online) return;
    final s = _status;
    final job = s?.job;
    final Duration wait;
    if (!_statusVerified ||
        s == null ||
        (job != null &&
            job.state != GuideJobState.paused &&
            job.state != GuideJobState.failed)) {
      // Building, or no answer yet: ask again, slower each time.
      wait = _delay;
      _delay = _doubled(_delay);
    } else if (job?.state == GuideJobState.paused) {
      wait = _maxDelay;
    } else if (job == null && s.buildReason == 'checking') {
      wait = _checkDelay;
      _checkDelay = _doubled(_checkDelay);
    } else {
      _delay = _firstDelay;
      _checkDelay = _checkingDelay;
      if (!_liveSupported) return;
      wait = _maxDelay;
    }
    _poll = _timer(wait, () {
      _poll = null;
      unawaited(_fetch(pollContent: _liveSupported));
    });
  }

  void _onNotification(ServerNotification n) {
    if (!_enabled || _disposed) return;
    if (n.type != 'story_guide_ready' && n.type != 'story_guide_failed') return;
    if ('${n.meta['bookId']}' != '$bookId') return;
    // Another edition's guide of the same book is not this card's.
    final noteFile = n.meta['fileId'];
    if (fileId != null && noteFile != null && '$noteFile' != '$fileId') return;
    if (n.type == 'story_guide_ready') _contentDirty = true;
    _delay = _firstDelay;
    unawaited(_fetch());
  }

  @override
  void dispose() {
    _disposed = true;
    _syncLive();
    _stopPoll();
    unawaited(_notes.cancel());
    super.dispose();
  }
}

/// The guide for the one file a book page shows. Guides are per file, so a
/// page that switches file gets a new one and the old one is released;
/// actions never reach another file's guide.
class ReadingGuideSlot<T> {
  ReadingGuideSlot(this._release);

  final void Function(T old) _release;
  T? _current;
  int? _fileId;

  T? get current => _current;

  T take(int fileId, T Function() make) {
    final current = _current;
    if (current != null && _fileId == fileId) return current;
    _fileId = fileId;
    _current = null;
    if (current != null) _release(current);
    return _current = make();
  }

  void dispose() {
    final current = _current;
    _current = null;
    _fileId = null;
    if (current != null) _release(current);
  }
}
