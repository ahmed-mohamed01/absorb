import 'dart:async';
import 'dart:convert';

import 'package:absorb/services/fork/reading_guide_controller.dart';
import 'package:absorb/services/fork/reading_guide_status.dart';
import 'package:absorb/services/fork/story_guide_socket.dart';
import 'package:absorb/services/server_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _running({String phase = 'lines'}) => {
  'canManage': true,
  'build': {'allowed': false},
  'job': {
    'kind': 'build',
    'state': 'running',
    'phase': phase,
    'done': 1,
    'total': 10,
  },
};
const _ready = {
  'canManage': true,
  'build': {'allowed': false},
  'guide': {'builtAt': '2026-11-26T10:00:00Z', 'coverage': 1.0},
};
const _none = {
  'canManage': true,
  'build': {'allowed': true},
};

class _FakeTimer implements Timer {
  _FakeTimer(this.delay, this.run);
  final Duration delay;
  final void Function() run;
  bool cancelled = false;
  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled;
  @override
  int get tick => 0;
}

class _Rig {
  _Rig({this.available = true, this.watch});

  final Stream<StoryGuideEvent> Function()? watch;
  var contentRefreshes = 0;

  bool? available;
  final timers = <_FakeTimer>[];
  final statusReplies = <({int code, Object? json, String? etag})>[];
  final actionReplies = <({int code, Object? json, String? etag})>[];
  final sentEtags = <String?>[];
  final actions = <String>[];
  final notifications = StreamController<ServerNotification>.broadcast();
  var statusCalls = 0;

  late final controller = ReadingGuideController(
    bookId: 7,
    fileId: 70,
    cacheKey: 'srv#u1:7',
    available: () async => available,
    status: (bookId, {String? etag}) async {
      expect(bookId, 7);
      statusCalls++;
      sentEtags.add(etag);
      return statusReplies.isEmpty
          ? (code: 304, json: null, etag: etag)
          : statusReplies.removeAt(0);
    },
    start: (id) async => _act('start'),
    retry: (id) async => _act('retry'),
    cancel: (id) async => _act('cancel'),
    update: (id) async => _act('update'),
    rebuild: (id) async => _act('rebuild'),
    remove: (id, {required bool keepFixes}) async =>
        _act(keepFixes ? 'delete keep' : 'delete all'),
    notifications: notifications.stream,
    watch: watch,
    refreshContent: () async {
      contentRefreshes++;
    },
    timer: (delay, run) {
      final t = _FakeTimer(delay, run);
      timers.add(t);
      return t;
    },
  );

  ({int code, Object? json, String? etag}) _act(String name) {
    actions.add(name);
    return actionReplies.removeAt(0);
  }

  _FakeTimer get live => timers.lastWhere((t) => !t.cancelled);
  bool get anyLive => timers.any((t) => !t.cancelled);

  Future<void> fire() async {
    final t = live;
    t.cancelled = true;
    t.run();
    await pump();
  }
}

Future<void> pump() => Future<void>.delayed(Duration.zero);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ReadingGuideController.forgetAll();
  });

  test(
    'live changes refresh the open guide, with polling as fallback',
    () async {
      final live = StreamController<StoryGuideEvent>.broadcast();
      final rig = _Rig(watch: () => live.stream);
      const settle = Duration(milliseconds: 180);
      rig.statusReplies.add((code: 200, json: _ready, etag: '"a"'));
      await rig.controller.load();
      expect(rig.live.delay, const Duration(seconds: 60));

      live.add(StoryGuideEvent.queueChanged);
      await Future<void>.delayed(settle);
      expect(rig.statusCalls, 1);

      final queued = {
        ..._ready,
        'job': {'state': 'queued', 'position': 3},
      };
      rig.statusReplies.add((code: 200, json: queued, etag: '"b"'));
      live.add(StoryGuideEvent.changed);
      await Future<void>.delayed(settle);
      expect(rig.statusCalls, 2);
      expect(rig.controller.status?.job?.position, 3);
      expect(rig.contentRefreshes, greaterThan(0));

      rig.statusReplies.add((
        code: 200,
        json: {
          ...queued,
          'job': {'state': 'queued', 'position': 1},
        },
        etag: '"c"',
      ));
      live.add(StoryGuideEvent.queueChanged);
      await Future<void>.delayed(settle);
      expect(rig.controller.status?.job?.position, 1);

      rig.statusReplies.add((
        code: 200,
        json: {
          ..._ready,
          'build': {'allowed': true},
        },
        etag: '"d"',
      ));
      live.add(StoryGuideEvent.changed);
      await Future<void>.delayed(settle);
      expect(readingGuideActions(rig.controller.status!).rebuild, isTrue);

      final refreshes = rig.contentRefreshes;
      rig.statusReplies.add((code: 503, json: null, etag: null));
      live.add(StoryGuideEvent.changed);
      await Future<void>.delayed(settle);
      expect(rig.contentRefreshes, refreshes + 1);
      expect(rig.controller.status?.hasGuide, isTrue);

      rig.controller.visible = false;
      expect(live.hasListener, isFalse);
      expect(rig.anyLive, isFalse);
      rig.controller.dispose();
      await live.close();
      await rig.notifications.close();
    },
  );

  test('cached status shows before the network answers', () async {
    SharedPreferences.setMockInitialValues({
      'fork_reading_guide_v1:srv#u1:7': jsonEncode({
        'etag': '"old"',
        'json': _ready,
      }),
    });
    final rig = _Rig();
    final seen = <bool>[];
    rig.controller.addListener(
      () => seen.add(rig.controller.status?.hasGuide ?? false),
    );
    final gate = Completer<void>();
    rig.statusReplies.add((code: 304, json: null, etag: '"old"'));
    unawaited(rig.controller.load().then((_) => gate.complete()));
    await gate.future;
    expect(seen.first, isTrue);
    expect(rig.sentEtags.single, '"old"');
    expect(rig.controller.status!.hasGuide, isTrue);
  });

  test('a cached status tells listeners once the buttons can act', () async {
    SharedPreferences.setMockInitialValues({
      'fork_reading_guide_v1:srv#u1:7': jsonEncode({
        'etag': '"old"',
        'json': _ready,
      }),
    });
    final rig = _Rig();
    final acts = <bool>[];
    rig.controller.addListener(() => acts.add(rig.controller.canAct));
    rig.statusReplies.add((code: 304, json: null, etag: '"old"'));
    await rig.controller.load();
    expect(rig.controller.canAct, isTrue);
    expect(acts.last, isTrue);
  });

  test('feature off sends nothing', () async {
    final rig = _Rig(available: false);
    await rig.controller.load();
    expect(rig.statusCalls, 0);
    expect(rig.controller.status, isNull);
  });

  test('feature off hides a cached status', () async {
    SharedPreferences.setMockInitialValues({
      'fork_reading_guide_v1:srv#u1:7': jsonEncode({
        'etag': '"old"',
        'json': _ready,
      }),
    });
    final rig = _Rig(available: false);
    await rig.controller.load();
    expect(rig.controller.status, isNull);
  });

  test('a fresh status is cached with its etag', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _ready, etag: '"e2"'));
    await rig.controller.load();
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(
      prefs.getString('fork_reading_guide_v1:srv#u1:7')!,
    );
    expect(saved['etag'], '"e2"');
    expect(saved['json']['guide'], isNotNull);
  });

  test('polls 5, 10, 20, 40, 60, 60 while running', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _running(), etag: '"a"'));
    await rig.controller.load();
    final delays = <int>[];
    for (var i = 0; i < 6; i++) {
      delays.add(rig.live.delay.inSeconds);
      rig.statusReplies.add((code: 200, json: _running(), etag: '"a"'));
      await rig.fire();
    }
    expect(delays, [5, 10, 20, 40, 60, 60]);
  });

  test('stops when the job is gone', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _running(), etag: '"a"'));
    await rig.controller.load();
    rig.statusReplies.add((code: 200, json: _ready, etag: '"b"'));
    await rig.fire();
    expect(rig.controller.status!.hasGuide, isTrue);
    expect(rig.anyLive, isFalse);
  });

  test('a failed fetch keeps the status and keeps polling', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _running(), etag: '"a"'));
    await rig.controller.load();
    rig.statusReplies.add((code: 0, json: null, etag: null));
    await rig.fire();
    expect(rig.controller.status!.job, isNotNull);
    expect(rig.anyLive, isTrue);
  });

  test('checking re-asks after 3 s', () async {
    final rig = _Rig();
    rig.statusReplies.add((
      code: 200,
      json: {
        'canManage': true,
        'build': {'allowed': false, 'reason': 'checking'},
      },
      etag: '"c"',
    ));
    await rig.controller.load();
    expect(rig.live.delay, const Duration(seconds: 3));
  });

  test('build adopts the 202 body and restarts the delay at 5 s', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _running(), etag: '"a"'));
    await rig.controller.load();
    rig.statusReplies.add((code: 200, json: _none, etag: '"n"'));
    await rig.fire(); // 5 s poll finds the job gone
    rig.actionReplies.add((
      code: 202,
      json: _running(phase: 'text'),
      etag: null,
    ));
    await rig.controller.build();
    expect(rig.actions, ['start']);
    expect(rig.controller.status!.job!.phase, 'text');
    expect(rig.live.delay, const Duration(seconds: 5));
    expect(rig.controller.takeError(), isNull);
    expect(rig.controller.busy, isFalse);
  });

  test('409 body is adopted without an error', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _none, etag: '"n"'));
    await rig.controller.load();
    rig.actionReplies.add((code: 409, json: _running(), etag: null));
    await rig.controller.build();
    expect(rig.controller.status!.job, isNotNull);
    expect(rig.controller.takeError(), isNull);
  });

  test('code 0 sets the start error once', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _none, etag: '"n"'));
    await rig.controller.load();
    rig.actionReplies.add((code: 0, json: null, etag: null));
    await rig.controller.build();
    expect(
      rig.controller.takeError(),
      "Couldn't start the Reading Guide build.",
    );
    expect(rig.controller.takeError(), isNull);
    expect(rig.controller.status!.buildAllowed, isTrue);
  });

  test('retry and cancel errors have their own words', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _none, etag: '"n"'));
    await rig.controller.load();
    rig.actionReplies.add((code: 500, json: null, etag: null));
    await rig.controller.retry();
    expect(
      rig.controller.takeError(),
      "Couldn't restart the Reading Guide build.",
    );
    rig.actionReplies.add((code: 503, json: null, etag: null));
    await rig.controller.cancel();
    expect(
      rig.controller.takeError(),
      "Couldn't stop the Reading Guide build.",
    );
  });

  test('update and rebuild adopt the job they start', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _ready, etag: '"r"'));
    await rig.controller.load();
    Map<String, dynamic> started(String kind) => {
      ..._ready,
      'job': {'kind': kind, 'state': 'queued'},
    };
    rig.actionReplies.add((code: 202, json: started('update'), etag: null));
    await rig.controller.update();
    expect(rig.controller.status!.job?.kind, 'update');
    rig.statusReplies.add((code: 200, json: _ready, etag: '"completed"'));
    await rig.fire();
    rig.actionReplies.add((code: 202, json: started('rebuild'), etag: null));
    await rig.controller.rebuild();
    expect(rig.controller.status!.job?.kind, 'rebuild');
    expect(rig.actions, ['update', 'rebuild']);
    expect(rig.controller.takeError(), isNull);
  });

  test('an update the server answers without a job says so', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _ready, etag: '"r"'));
    await rig.controller.load();
    rig.actionReplies.add((code: 409, json: _ready, etag: null));
    await rig.controller.update();
    expect(rig.controller.takeError(), "The server didn't start the build.");
  });

  test('delete passes the fixes choice and adopts the empty status', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _ready, etag: '"r"'));
    await rig.controller.load();
    rig.actionReplies.add((code: 200, json: _none, etag: null));
    rig.statusReplies.add((code: 200, json: _none, etag: '"none"'));
    await rig.controller.delete(keepFixes: true);
    expect(rig.controller.status!.hasGuide, isFalse);
    rig.actionReplies.add((code: 200, json: _none, etag: null));
    await rig.controller.delete(keepFixes: false);
    expect(rig.actions, ['delete keep', 'delete all']);
    expect(rig.controller.takeError(), isNull);
  });

  test('a failed delete keeps the guide and says so', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _ready, etag: '"r"'));
    await rig.controller.load();
    rig.actionReplies.add((code: 500, json: null, etag: null));
    await rig.controller.delete(keepFixes: true);
    expect(rig.controller.status!.hasGuide, isTrue);
    expect(rig.controller.takeError(), "Couldn't delete the Reading Guide.");
  });

  test('403 on an action refreshes the status', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _none, etag: '"n"'));
    await rig.controller.load();
    rig.actionReplies.add((
      code: 403,
      json: {'message': 'Missing permission'},
      etag: null,
    ));
    rig.statusReplies.add((
      code: 200,
      json: {
        'canManage': false,
        'build': {'allowed': false},
      },
      etag: '"r"',
    ));
    await rig.controller.build();
    await pump();
    expect(rig.controller.status!.canManage, isFalse);
  });

  test(
    'notification for this book refreshes now; other book ignored',
    () async {
      final rig = _Rig();
      rig.statusReplies.add((code: 200, json: _running(), etag: '"a"'));
      await rig.controller.load();
      final calls = rig.statusCalls;
      rig.notifications.add(
        const ServerNotification(
          id: 1,
          type: 'story_guide_ready',
          title: 'x',
          meta: {'bookId': 8},
        ),
      );
      rig.notifications.add(
        const ServerNotification(
          id: 4,
          type: 'story_guide_ready',
          title: 'x',
          meta: {'bookId': 7, 'fileId': 71},
        ),
      );
      rig.notifications.add(
        const ServerNotification(
          id: 2,
          type: 'book_request_approved',
          title: 'x',
          meta: {'bookId': 7},
        ),
      );
      await pump();
      expect(rig.statusCalls, calls);
      rig.statusReplies.add((code: 200, json: _ready, etag: '"b"'));
      rig.notifications.add(
        const ServerNotification(
          id: 3,
          type: 'story_guide_ready',
          title: 'x',
          meta: {'bookId': 7, 'fileId': 70},
        ),
      );
      await pump();
      await pump();
      expect(rig.statusCalls, calls + 1);
      expect(rig.controller.status!.hasGuide, isTrue);
    },
  );

  test('not visible pauses polling; visible again resumes', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _running(), etag: '"a"'));
    await rig.controller.load();
    expect(rig.anyLive, isTrue);
    rig.controller.visible = false;
    expect(rig.anyLive, isFalse);
    rig.controller.visible = true;
    await pump();
    expect(rig.anyLive, isTrue);
  });

  test('coming back mid-build asks at once', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _running(), etag: '"a"'));
    await rig.controller.load();
    rig.controller.visible = false;
    final calls = rig.statusCalls;
    rig.controller.visible = true;
    await pump();
    expect(rig.statusCalls, calls + 1);
  });

  test(
    'an unknown feature check keeps the cached status, sends nothing',
    () async {
      SharedPreferences.setMockInitialValues({
        'fork_reading_guide_v1:srv#u1:7': jsonEncode({
          'etag': '"old"',
          'json': _ready,
        }),
      });
      final rig = _Rig(available: null);
      await rig.controller.load();
      expect(rig.controller.status!.hasGuide, isTrue);
      expect(rig.statusCalls, 0);
    },
  );

  test('the feature check is asked again when back online', () async {
    final rig = _Rig(available: null);
    await rig.controller.load();
    expect(rig.statusCalls, 0);
    rig.available = true;
    rig.statusReplies.add((code: 200, json: _ready, etag: '"r"'));
    rig.controller.online = false;
    rig.controller.online = true;
    await pump();
    await pump();
    expect(rig.statusCalls, 1);
    expect(rig.controller.status!.hasGuide, isTrue);
  });

  test(
    'offline stops the poll and sends nothing; online asks at once',
    () async {
      final rig = _Rig();
      rig.statusReplies.add((code: 200, json: _running(), etag: '"a"'));
      await rig.controller.load();
      rig.controller.online = false;
      expect(rig.anyLive, isFalse);
      rig.actionReplies.add((code: 202, json: _running(), etag: null));
      await rig.controller.cancel();
      expect(rig.actions, isEmpty);
      final calls = rig.statusCalls;
      rig.controller.online = true;
      await pump();
      expect(rig.statusCalls, calls + 1);
    },
  );

  test('a first status that fails is asked again', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 0, json: null, etag: null));
    await rig.controller.load();
    expect(rig.controller.status, isNull);
    expect(rig.anyLive, isTrue);
    rig.statusReplies.add((code: 200, json: _ready, etag: '"r"'));
    await rig.fire();
    expect(rig.controller.status!.hasGuide, isTrue);
  });

  test(
    'cached actions stay disabled until the first status is validated',
    () async {
      SharedPreferences.setMockInitialValues({
        'fork_reading_guide_v1:slow': jsonEncode({
          'etag': '"old"',
          'json': _running(),
        }),
      });
      final held = Completer<({int code, Object? json, String? etag})>();
      var actionCalls = 0;
      final slow = ReadingGuideController(
        bookId: 7,
        cacheKey: 'slow',
        available: () async => true,
        status: (_, {String? etag}) => held.future,
        start: (_) async => (code: 202, json: _running(), etag: null),
        retry: (_) async => (code: 200, json: _running(), etag: null),
        cancel: (_) async {
          actionCalls++;
          return (code: 200, json: _none, etag: null);
        },
        notifications: const Stream.empty(),
        timer: (d, r) => _FakeTimer(d, r),
      );
      addTearDown(slow.dispose);
      final loaded = slow.load();
      await pump();
      expect(slow.status!.job, isNotNull);
      expect(slow.canAct, isFalse);
      await slow.cancel();
      expect(actionCalls, 0);
      held.complete((code: 304, json: null, etag: '"old"'));
      await loaded;
      expect(slow.canAct, isTrue);
      await slow.cancel();
      expect(actionCalls, 1);
    },
  );

  test('a status reply sent before an action does not undo it', () async {
    final held = Completer<({int code, Object? json, String? etag})>();
    var calls = 0;
    final controller = ReadingGuideController(
      bookId: 7,
      cacheKey: 'slow-poll',
      available: () async => true,
      status: (_, {String? etag}) async {
        if (++calls == 1) return (code: 200, json: _running(), etag: '"first"');
        return held.future;
      },
      start: (_) async => (code: 202, json: _running(), etag: null),
      retry: (_) async => (code: 200, json: _running(), etag: null),
      cancel: (_) async => (code: 200, json: _none, etag: null),
      notifications: const Stream.empty(),
      timer: (d, r) => _FakeTimer(d, r),
    );
    addTearDown(controller.dispose);
    await controller.load();
    controller.visible = false;
    controller.visible = true;
    expect(calls, 2);
    await controller.cancel();
    held.complete((code: 200, json: _running(), etag: '"old"'));
    await pump();
    expect(controller.status!.job, isNull);
  });

  test('a failed job is not polled; a paused one waits 60 s', () async {
    final rig = _Rig();
    rig.statusReplies.add((
      code: 200,
      json: {
        'canManage': true,
        'build': {'allowed': false},
        'job': {'kind': 'build', 'state': 'failed', 'phase': 'lines'},
      },
      etag: '"f"',
    ));
    await rig.controller.load();
    expect(rig.anyLive, isFalse);

    final paused = _Rig();
    paused.statusReplies.add((
      code: 200,
      json: {
        'canManage': true,
        'build': {'allowed': false},
        'job': {'kind': 'build', 'state': 'paused', 'phase': 'lines'},
      },
      etag: '"p"',
    ));
    await paused.controller.load();
    expect(paused.live.delay, const Duration(seconds: 60));
  });

  test('checking backs off too', () async {
    final rig = _Rig();
    const checking = {
      'canManage': true,
      'build': {'allowed': false, 'reason': 'checking'},
    };
    rig.statusReplies.add((code: 200, json: checking, etag: '"c"'));
    await rig.controller.load();
    final delays = <int>[];
    for (var i = 0; i < 3; i++) {
      delays.add(rig.live.delay.inSeconds);
      rig.statusReplies.add((code: 200, json: checking, etag: '"c"'));
      await rig.fire();
    }
    expect(delays, [3, 6, 12]);
  });

  test('a 403 on an action says so', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _none, etag: '"n"'));
    await rig.controller.load();
    rig.actionReplies.add((code: 403, json: null, etag: null));
    await rig.controller.build();
    expect(
      rig.controller.takeError(),
      "You can no longer build Reading Guides.",
    );
  });

  test('a build the server refuses says so', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _none, etag: '"n"'));
    await rig.controller.load();
    rig.actionReplies.add((
      code: 409,
      json: {
        'canManage': true,
        'build': {'allowed': false, 'reason': 'too-short'},
      },
      etag: null,
    ));
    await rig.controller.build();
    expect(rig.controller.takeError(), "The server didn't start the build.");
  });

  test('an action that could not be read asks for the status', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _running(), etag: '"a"'));
    await rig.controller.load();
    final calls = rig.statusCalls;
    rig.actionReplies.add((code: 0, json: null, etag: null));
    await rig.controller.cancel();
    await pump();
    expect(rig.statusCalls, calls + 1);
  });

  test(
    'a second controller for the same book has its status at once',
    () async {
      final rig = _Rig();
      rig.statusReplies.add((code: 200, json: _ready, etag: '"r"'));
      await rig.controller.load();
      final again = _Rig();
      expect(again.controller.status!.hasGuide, isTrue);
    },
  );

  test('ensureLoaded loads once', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _ready, etag: '"r"'));
    rig.controller.ensureLoaded();
    rig.controller.ensureLoaded();
    await pump();
    await pump();
    await pump();
    expect(rig.statusCalls, 1);
  });

  test('dispose cancels the timer and later replies do not notify', () async {
    final rig = _Rig();
    rig.statusReplies.add((code: 200, json: _running(), etag: '"a"'));
    await rig.controller.load();
    final slow = Completer<({int code, Object? json, String? etag})>();
    final gone = ReadingGuideController(
      bookId: 7,
      cacheKey: 'k',
      available: () async => true,
      status: (_, {String? etag}) => slow.future,
      start: (_) async => (code: 0, json: null, etag: null),
      retry: (_) async => (code: 0, json: null, etag: null),
      cancel: (_) async => (code: 0, json: null, etag: null),
      notifications: const Stream.empty(),
      timer: (d, r) => _FakeTimer(d, r),
    );
    var notified = 0;
    gone.addListener(() => notified++);
    unawaited(gone.load());
    await pump();
    final before = notified;
    gone.dispose();
    slow.complete((code: 200, json: _ready, etag: '"x"'));
    await pump();
    expect(notified, before);

    rig.controller.dispose();
    expect(rig.anyLive, isFalse);
    expect(rig.notifications.hasListener, isFalse);
  });
}
