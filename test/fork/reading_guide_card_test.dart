import 'dart:async';

import 'package:absorb/services/fork/story_guide_socket.dart';
import 'package:absorb/widgets/fork/reading_guide_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _Reply = ({int code, Object? json, String? etag});

Map<String, dynamic> _job(String state, {String? reason, bool manage = true}) =>
    {
      'canManage': manage,
      'build': {'allowed': false},
      'job': {
        'kind': 'build',
        'state': state,
        'phase': 'lines',
        'reason': ?reason,
        if (manage) 'done': 13,
        if (manage) 'total': 38,
        if (manage) 'minutesLeft': 12,
      },
    };
const _canBuild = {
  'canManage': true,
  'build': {'allowed': true},
  'estimate': {'minutes': 25},
};
const _outdated = {
  'canManage': true,
  'build': {'allowed': true},
  'guide': {
    'builtAt': '2026-11-26T10:00:00Z',
    'coverage': 1.0,
    'outdated': true,
  },
  'estimate': {'minutes': 25},
  'updateEstimate': {'minutes': 6},
};
const _ready = {
  'canManage': true,
  'build': {'allowed': false},
  'guide': {'builtAt': '2026-11-26T10:00:00Z', 'coverage': 1.0},
};

class _Rig {
  _Rig(this.first, {this.on = true, this.live});
  final Map<String, dynamic> first;
  var statusReads = 0;
  final nextStatuses = <Map<String, dynamic>>[];
  final bool on;
  final Stream<StoryGuideEvent>? live;
  final actions = <String>[];
  late final controller = ReadingGuideController(
    bookId: 7,
    cacheKey: 'k',
    available: () async => on,
    status: (_, {String? etag}) async {
      statusReads++;
      return (
        code: 200,
        json: nextStatuses.isEmpty ? first : nextStatuses.removeAt(0),
        etag: '"$statusReads"',
      );
    },
    start: (_) async => _act('start'),
    retry: (_) async => _act('retry'),
    cancel: (_) async => _act('cancel'),
    update: (_) async => _act('update'),
    rebuild: (_) async => _act('rebuild'),
    remove: (_, {required bool keepFixes}) async =>
        _act(keepFixes ? 'delete keep' : 'delete all'),
    notifications: const Stream.empty(),
    watch: live == null ? null : () => live!,
    timer: (d, r) => _NoTimer(),
  );
  _Reply _act(String name) {
    actions.add(name);
    // The server answers a build with its new job.
    return (
      code: 202,
      json: switch (name) {
        'start' || 'update' || 'rebuild' => _job('queued'),
        'delete keep' || 'delete all' => _canBuild,
        _ => first,
      },
      etag: null,
    );
  }
}

Future<_Rig> _pump(
  WidgetTester tester,
  Map<String, dynamic> status, {
  Widget? storySoFar,
  Widget? fallback,
  VoidCallback? onOpen,
  bool on = true,
  bool offline = false,
  double after = 0,
  Stream<StoryGuideEvent>? live,
}) async {
  final rig = _Rig(status, on: on, live: live);
  await tester.runAsync(rig.controller.load);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ListView(
          children: [
            ReadingGuideCard(
              controller: rig.controller,
              offline: offline,
              storySoFar: storySoFar,
              chapterLabel: 'Ch 13',
              fallback: fallback,
              onOpenConstellations: onOpen ?? () {},
            ),
            if (after > 0) SizedBox(height: after),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  addTearDown(rig.controller.dispose);
  return rig;
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('READING GUIDE'));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _overGuide(String state, {bool manage = true}) => {
  ..._job(state, manage: manage),
  'guide': {'builtAt': '2026-11-26T10:00:00Z', 'coverage': 1.0},
};

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ReadingGuideController.forgetAll();
  });

  testWidgets('source deletion always warns even with zero copies', (
    tester,
  ) async {
    await _pump(tester, {
      ..._ready,
      'guide': {'copies': 0},
    });
    await _open(tester);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('deletes any dependent copies'), findsOneWidget);
  });

  testWidgets('the open card offers Rebuild after the live job completes', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final live = StreamController<StoryGuideEvent>.broadcast();
    addTearDown(live.close);
    final rig = await _pump(tester, _overGuide('running'), live: live.stream);
    await _open(tester);
    expect(find.text('Rebuild from scratch'), findsNothing);

    rig.nextStatuses.add(_outdated);
    await tester.runAsync(() async {
      live.add(StoryGuideEvent.changed);
      await Future<void>.delayed(const Duration(milliseconds: 180));
    });
    await tester.pumpAndSettle();
    expect(find.text('Rebuild from scratch'), findsOneWidget);
    expect(find.text('Update'), findsOneWidget);
  });

  const source = {
    'bookId': 4,
    'fileId': 17,
    'title': 'First edition',
    'format': 'epub',
  };

  testWidgets('delete asks again when the number of dependent copies changes', (
    tester,
  ) async {
    final zero = {
      ..._ready,
      'guide': {'copies': 0},
    };
    final two = {
      ..._ready,
      'guide': {'copies': 2},
    };
    final rig = await _pump(tester, zero);
    await _open(tester);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dependent copies: 0'), findsOneWidget);

    rig.nextStatuses.addAll([two, two]);
    await tester.tap(find.text('Delete guide, keep fixes'));
    await tester.pumpAndSettle();
    expect(rig.actions, isEmpty);
    expect(find.textContaining('Dependent copies: 2'), findsOneWidget);
    await tester.tap(find.text('Delete guide and fixes'));
    await tester.pumpAndSettle();
    expect(rig.actions, ['delete all']);
  });

  testWidgets('delete warns about dependents of a copy with no source', (
    tester,
  ) async {
    final rig = await _pump(tester, {
      ..._ready,
      'guide': {'origin': 'copy', 'copies': 2},
    });
    await _open(tester);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('may also delete'), findsOneWidget);
    expect(find.textContaining('Dependent copies: 2'), findsOneWidget);
    await tester.tap(find.text('Delete guide, keep fixes'));
    await tester.pumpAndSettle();
    expect(rig.actions, ['delete keep']);
  });

  testWidgets('local copy delete ignores unseen changes to the source', (
    tester,
  ) async {
    final rig = await _pump(tester, {
      ..._ready,
      'guide': {'origin': 'copy', 'source': source, 'copies': 1},
    });
    await _open(tester);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dependent copies:'), findsNothing);

    rig.nextStatuses.add({
      ..._overGuide('running'),
      'guide': {'origin': 'copy', 'source': source, 'copies': 2},
    });
    await tester.tap(find.text('Delete guide, keep fixes'));
    await tester.pumpAndSettle();
    expect(find.text('Delete the Reading Guide?'), findsNothing);
    expect(rig.actions, ['delete keep']);
  });

  testWidgets('update asks again when the file starts following a source', (
    tester,
  ) async {
    final rig = await _pump(tester, _outdated);
    await _open(tester);
    final confirm = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Update'),
    );
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Affected edition · This edition'),
      findsOneWidget,
    );

    final followed = {
      ..._outdated,
      'guide': {'origin': 'copy', 'source': source, 'outdated': true},
    };
    rig.nextStatuses.addAll([followed, followed]);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(rig.actions, isEmpty);
    expect(
      find.textContaining('Affected edition · First edition'),
      findsOneWidget,
    );
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(rig.actions, ['update']);
  });

  testWidgets('a followed copy shows provenance and names the update target', (
    tester,
  ) async {
    await _pump(tester, {
      ..._outdated,
      'guide': {'origin': 'copy', 'source': source, 'outdated': true},
    }, storySoFar: const Text('Recap content'));
    await _open(tester);
    expect(
      find.text('Copied from First edition (EPUB · file 17)'),
      findsOneWidget,
    );
    expect(find.text('Recap content'), findsOneWidget);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Affected edition · First edition'),
      findsOneWidget,
    );
  });

  testWidgets('quota pause offers cancel and names the followed job target', (
    tester,
  ) async {
    final status = _job('paused', reason: 'provider-down');
    (status['job'] as Map)['quota'] = {};
    status['guide'] = {'origin': 'copy', 'source': source};
    final rig = await _pump(tester, status);
    await _open(tester);
    expect(find.text('Waiting for the AI quota'), findsWidgets);
    expect(find.text('Try again'), findsNothing);
    await tester.tap(find.text('Cancel build'));
    await tester.pumpAndSettle();
    expect(rig.actions, isEmpty);
    expect(
      find.textContaining('Affected edition · First edition'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel build').last);
    await tester.pumpAndSettle();
    expect(rig.actions, ['cancel']);
  });

  testWidgets('collapsed by default shows header only', (tester) async {
    await _pump(tester, _canBuild);
    expect(find.text('READING GUIDE'), findsOneWidget);
    expect(find.text('Not built yet'), findsOneWidget);
    expect(find.text('Build Reading Guide'), findsNothing);
  });

  testWidgets('tap header opens and shows Build', (tester) async {
    await _pump(tester, _canBuild);
    await _open(tester);
    expect(find.text('Build Reading Guide'), findsOneWidget);
    expect(find.text('About 25 minutes'), findsOneWidget);
  });

  testWidgets('Build asks first, Cancel does nothing', (tester) async {
    final rig = await _pump(tester, _canBuild);
    await _open(tester);
    await tester.tap(find.text('Build Reading Guide'));
    await tester.pumpAndSettle();
    expect(find.text('Build a Reading Guide?'), findsOneWidget);
    expect(
      find.text(
        "Your server's AI reads the whole book once, in about 25 minutes. "
        'Everyone who reads this book can use it.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(rig.actions, isEmpty);
  });

  testWidgets('Build then Build calls start once', (tester) async {
    final rig = await _pump(tester, _canBuild);
    await _open(tester);
    await tester.tap(find.text('Build Reading Guide'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Build'));
    await tester.pumpAndSettle();
    expect(rig.actions, ['start']);
  });

  testWidgets('running shows percent in header and phase line when opened', (
    tester,
  ) async {
    await _pump(tester, _job('running'));
    expect(find.text('Building · 67%'), findsOneWidget);
    await _open(tester);
    expect(find.text('Writing descriptions, chapter 14 of 38'), findsOneWidget);
    expect(
      find.textContaining('Step 4 of 5 · About 12 minutes left.'),
      findsOneWidget,
    );
    expect(find.text('Cancel build'), findsOneWidget);
  });

  testWidgets('failed shows reason and Try again calls retry', (tester) async {
    final rig = await _pump(tester, _job('failed', reason: 'low-coverage'));
    expect(find.text('Build failed'), findsOneWidget);
    await _open(tester);
    expect(
      find.text(
        'The AI provider refused too much of this book. A different model may work.',
      ),
      findsOneWidget,
    );
    expect(find.text('Dismiss'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(rig.actions, isEmpty);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Try again'),
      ),
    );
    await tester.pumpAndSettle();
    expect(rig.actions, ['retry']);
  });

  testWidgets('over-estimate pause shows Continue and Cancel build', (
    tester,
  ) async {
    await _pump(tester, _job('paused', reason: 'over-estimate'));
    await _open(tester);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Cancel build'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('non-manager sees no Build button', (tester) async {
    await _pump(tester, {
      'canManage': false,
      'build': {'allowed': false},
    });
    await _open(tester);
    expect(find.text('Build Reading Guide'), findsNothing);
    expect(
      find.text(
        'No Reading Guide yet. Someone with permission to build Reading Guides '
        'can build one for this book.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('non-manager sees someone else\'s build without numbers', (
    tester,
  ) async {
    await _pump(tester, _job('running', manage: false));
    expect(find.text('Being built'), findsOneWidget);
    await _open(tester);
    expect(find.text('Being built · Writing descriptions'), findsOneWidget);
    expect(find.text('Cancel build'), findsNothing);
  });

  testWidgets('ready with storySoFar shows it and Open guide calls back', (
    tester,
  ) async {
    var opened = 0;
    await _pump(
      tester,
      _ready,
      storySoFar: const Text('recap here'),
      onOpen: () => opened++,
    );
    expect(find.text('Ready · up to Ch 13'), findsOneWidget);
    await _open(tester);
    expect(find.text('recap here'), findsOneWidget);
    expect(find.text('Built Nov 26 · whole book'), findsOneWidget);
    await tester.tap(find.text('Open guide'));
    expect(opened, 1);
  });

  testWidgets('ready without storySoFar still offers Open guide', (
    tester,
  ) async {
    await _pump(tester, _ready);
    await _open(tester);
    expect(find.text('Open guide'), findsOneWidget);
    expect(find.text('Opens in the reader'), findsNothing);
  });

  testWidgets('an out of date guide shows Update; it asks first', (
    tester,
  ) async {
    final rig = await _pump(tester, _outdated);
    expect(find.text('Update available'), findsOneWidget);
    await _open(tester);
    expect(
      find.text('Updating keeps fixes people have made. About 6 minutes.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.text('Update the Reading Guide?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Update'),
      ),
    );
    await tester.pumpAndSettle();
    expect(rig.actions, ['update']);
  });

  testWidgets('Rebuild from scratch asks first', (tester) async {
    final rig = await _pump(tester, _outdated);
    await _open(tester);
    await tester.tap(find.text('Rebuild from scratch'));
    await tester.pumpAndSettle();
    expect(
      find.text('Rebuild the Reading Guide from scratch?'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Replaces the guide for everyone who reads this book. Fixes made '
        'for everyone are kept. About 25 minutes.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(rig.actions, isEmpty);
    await tester.tap(find.text('Rebuild from scratch'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Rebuild'));
    await tester.pumpAndSettle();
    expect(rig.actions, ['rebuild']);
  });

  testWidgets('Delete offers keeping fixes or deleting them', (tester) async {
    final rig = await _pump(tester, _ready);
    await _open(tester);
    expect(find.text('Rebuild from scratch'), findsNothing);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete the Reading Guide?'), findsOneWidget);
    expect(
      find.textContaining('Everyone who reads this book loses it.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Delete guide, keep fixes'));
    await tester.pumpAndSettle();
    expect(rig.actions, ['delete keep']);
  });

  testWidgets('Delete during a rebuild says the build stops too', (
    tester,
  ) async {
    final rig = await _pump(tester, _overGuide('running'));
    await _open(tester);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('The build in progress stops too.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Delete guide and fixes'));
    await tester.pumpAndSettle();
    expect(rig.actions, ['delete all']);
  });

  testWidgets('a reader sees no Update, Rebuild or Delete', (tester) async {
    await _pump(tester, {..._outdated, 'canManage': false});
    await _open(tester);
    expect(find.text('Update'), findsNothing);
    expect(find.text('Rebuild from scratch'), findsNothing);
    expect(find.text('Delete'), findsNothing);
  });

  testWidgets('a failed rebuild still shows Story so far and Open guide', (
    tester,
  ) async {
    await _pump(
      tester,
      _overGuide('failed'),
      storySoFar: const Text('recap here'),
    );
    await _open(tester);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('recap here'), findsOneWidget);
    expect(find.text('Open guide'), findsOneWidget);
  });

  testWidgets('a reader sees Ready while a rebuild runs', (tester) async {
    await _pump(
      tester,
      _overGuide('running', manage: false),
      storySoFar: const Text('recap here'),
    );
    expect(find.text('Ready · up to Ch 13'), findsOneWidget);
    await _open(tester);
    expect(find.textContaining('Being built'), findsNothing);
    expect(find.text('Open guide'), findsOneWidget);
  });

  testWidgets('a reader sees a failed build as failed', (tester) async {
    await _pump(tester, _job('failed', manage: false));
    await _open(tester);
    expect(find.textContaining('Being built'), findsNothing);
    expect(
      find.text(
        'The last build failed. Someone who can build Reading Guides can try '
        'again.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a reader sees a paused build as paused', (tester) async {
    await _pump(tester, _job('paused', manage: false));
    await _open(tester);
    expect(
      find.text('Paused. Someone who can build Reading Guides can resume it.'),
      findsOneWidget,
    );
  });

  testWidgets('offline, Build cannot be tapped', (tester) async {
    await _pump(tester, _canBuild, offline: true);
    await _open(tester);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Build Reading Guide'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('scrolling away and back keeps the card open', (tester) async {
    await _pump(tester, _canBuild, after: 5000);
    await _open(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -4000));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 4000));
    await tester.pumpAndSettle();
    expect(find.text('Build Reading Guide'), findsOneWidget);
  });

  testWidgets('hidden when readingGuideCardShows is false', (tester) async {
    await _pump(tester, {
      'canManage': true,
      'build': {'allowed': false, 'reason': 'too-short'},
    });
    expect(find.text('READING GUIDE'), findsNothing);
  });

  testWidgets('fallback shows where the card does not', (tester) async {
    await _pump(tester, {
      'canManage': true,
      'build': {'allowed': false, 'reason': 'too-short'},
    }, fallback: const Text('old story'));
    expect(find.text('old story'), findsOneWidget);
  });

  testWidgets('fallback shows when the server has no guides', (tester) async {
    await _pump(tester, _ready, fallback: const Text('old story'), on: false);
    expect(find.text('READING GUIDE'), findsNothing);
    expect(find.text('old story'), findsOneWidget);
  });

  testWidgets('fallback hides once the card shows', (tester) async {
    await _pump(tester, _ready, fallback: const Text('old story'));
    expect(find.text('READING GUIDE'), findsOneWidget);
    expect(find.text('old story'), findsNothing);
  });
}

class _NoTimer implements Timer {
  @override
  void cancel() {}
  @override
  bool get isActive => false;
  @override
  int get tick => 0;
}
