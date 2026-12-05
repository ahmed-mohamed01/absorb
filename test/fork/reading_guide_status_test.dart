import 'package:absorb/services/fork/reading_guide_status.dart';
import 'package:flutter_test/flutter_test.dart';

ReadingGuideStatus _status(Map<String, dynamic> json) =>
    ReadingGuideStatus.fromJson(json)!;

Map<String, dynamic> _job(
  String state, {
  String phase = 'lines',
  int? position,
}) => {
  'canManage': true,
  'build': {'allowed': false},
  'guide': null,
  'job': {
    'kind': 'build',
    'state': state,
    'phase': phase,
    'position': ?position,
  },
};

void main() {
  test('quota presence and timing override the legacy provider error', () {
    GuideJob parse(Map<String, dynamic> quota) => GuideJob.fromJson({
      'state': 'paused',
      'reason': 'provider-down',
      'quota': quota,
    })!;

    expect(parse({}).waitingForQuota, isTrue);
    expect(readingGuideReasonText(parse({})), 'Waiting for the AI quota');
    const until = '2026-12-04T14:00:00Z';
    expect(
      readingGuideReasonText(parse({'until': until, 'known': true})),
      contains('Quota resets'),
    );
    expect(
      readingGuideReasonText(parse({'until': until, 'known': false})),
      contains('Next check'),
    );
  });

  test('imported guide identifies its origin without a source edition', () {
    final status = ReadingGuideStatus.fromJson({
      'canManage': true,
      'build': {'allowed': true},
      'guide': {'origin': 'import', 'copies': 2},
    })!;
    expect(status.provenance, 'Imported guide');
    expect(status.source, isNull);
    expect(status.copies, 2);
  });

  test(
    'unknown origins and incomplete source identities cannot authorize actions',
    () {
      for (final guide in [
        {'origin': 'unrecognized'},
        {
          'origin': 'copy',
          'source': {'bookId': 9},
        },
      ]) {
        expect(
          ReadingGuideStatus.fromJson({
            'canManage': true,
            'build': {'allowed': true},
            'guide': guide,
          }),
          isNull,
        );
      }
    },
  );

  test('fromJson parses a manager\'s running job', () {
    final s = _status({
      'canManage': true,
      'build': {'allowed': false},
      'guide': null,
      'job': {
        'kind': 'build',
        'state': 'running',
        'phase': 'lines',
        'done': 13,
        'total': 38,
        'minutesLeft': 12,
      },
    });
    final job = s.job!;
    expect(job.state, GuideJobState.running);
    expect(job.minutesLeft, 12);
    expect(readingGuidePercent(job), 34);
    expect(
      readingGuidePhaseLine(job),
      'Writing descriptions, chapter 14 of 38',
    );
    expect(readingGuideStep('lines'), 4);
    expect(readingGuideHeader(s), 'Building · 67%');
    expect(readingGuideOverallPercent(job), 67);
  });

  test('non-manager running job has no numbers', () {
    final s = _status({
      'canManage': false,
      'build': {'allowed': false},
      'job': {'kind': 'build', 'state': 'running', 'phase': 'names'},
    });
    expect(readingGuideOverallPercent(s.job!), isNull);
    expect(readingGuideHeader(s), 'Being built');
    expect(readingGuidePhaseLine(s.job!), 'Finding names');
    expect(readingGuidePercent(s.job!), isNull);
  });

  test('phase labels and steps', () {
    GuideJob job(String phase) => _status(_job('running', phase: phase)).job!;
    expect(readingGuidePhaseLine(job('text')), 'Reading the book');
    expect(readingGuidePhaseLine(job('review')), "Checking who's who");
    expect(readingGuidePhaseLine(job('lines')), 'Writing descriptions');
    expect(readingGuidePhaseLine(job('assemble')), 'Finishing up');
    expect(readingGuidePhaseLine(job('mystery')), 'Building');
    expect(readingGuideStep('text'), 1);
    expect(readingGuideStep('assemble'), 5);
    expect(readingGuideStep('mystery'), 0);
  });

  test('queue position', () {
    expect(
      readingGuideHeader(_status(_job('queued', position: 3))),
      'Waiting · 2 books ahead',
    );
    expect(
      readingGuideHeader(_status(_job('queued', position: 2))),
      'Waiting · 1 book ahead',
    );
    expect(
      readingGuideHeader(_status(_job('queued', position: 1))),
      'Waiting to start',
    );
    expect(readingGuideHeader(_status(_job('queued'))), 'Waiting to start');
  });

  test('paused and failed headers', () {
    expect(readingGuideHeader(_status(_job('paused'))), 'Paused');
    expect(readingGuideHeader(_status(_job('failed'))), 'Build failed');
  });

  test('card hides when a manager cannot build and nothing exists', () {
    final tooShort = _status({
      'canManage': true,
      'build': {'allowed': false, 'reason': 'too-short'},
      'guide': null,
      'job': null,
    });
    expect(readingGuideCardShows(tooShort), isFalse);

    final checking = _status({
      'canManage': true,
      'build': {'allowed': false, 'reason': 'checking'},
    });
    expect(readingGuideCardShows(checking), isTrue);
    expect(readingGuideHeader(checking), 'Checking this book');

    final reader = _status({
      'canManage': false,
      'build': {'allowed': false},
    });
    expect(readingGuideCardShows(reader), isTrue);
    expect(readingGuideHeader(reader), 'Not built yet');

    final canBuild = _status({
      'canManage': true,
      'build': {'allowed': true},
      'estimate': {'minutes': 25},
    });
    expect(readingGuideCardShows(canBuild), isTrue);
    expect(canBuild.buildAllowed, isTrue);
    expect(canBuild.estimateMinutes, 25);
  });

  test('ready header and built line', () {
    final whole = _status({
      'canManage': true,
      'build': {'allowed': false},
      'guide': {'builtAt': '2026-11-26T10:00:00Z', 'coverage': 1.0},
    });
    expect(whole.hasGuide, isTrue);
    expect(readingGuideCardShows(whole), isTrue);
    expect(
      readingGuideHeader(whole, chapterLabel: 'Ch 13'),
      'Ready · up to Ch 13',
    );
    expect(readingGuideHeader(whole), 'Ready');
    expect(readingGuideBuiltLine(whole), 'Built Nov 26 · whole book');

    final part = _status({
      'canManage': true,
      'build': {'allowed': false},
      'guide': {'builtAt': '2026-11-26T10:00:00Z', 'coverage': 0.62},
    });
    expect(readingGuideBuiltLine(part), 'Built Nov 26 · 62% of the book');
  });

  test('a running rebuild over a ready guide reads as building', () {
    final s = _status({
      'canManage': true,
      'build': {'allowed': false},
      'guide': {'builtAt': '2026-11-26T10:00:00Z', 'coverage': 1.0},
      'job': {'kind': 'rebuild', 'state': 'running', 'phase': 'text'},
    });
    expect(readingGuideHeader(s), 'Building');
  });

  test('reason sentences', () {
    GuideJob job(String state, String reason) => _status({
      'canManage': true,
      'build': {'allowed': false},
      'job': {
        'kind': 'build',
        'state': state,
        'phase': 'lines',
        'reason': reason,
      },
    }).job!;
    expect(
      readingGuideReasonText(job('failed', 'low-coverage')),
      'The AI provider refused too much of this book. A different model may work.',
    );
    expect(
      readingGuideReasonText(job('paused', 'provider-down')),
      "Paused: the AI provider isn't responding. It'll keep trying.",
    );
    expect(
      readingGuideReasonText(job('failed', 'nonsense')),
      "The Reading Guide couldn't be built.",
    );
    expect(readingGuideReasonText(job('paused', 'nonsense')), 'Paused.');
    expect(
      readingGuideReasonText(job('failed', 'requester')),
      'The person who started this build can no longer build Reading Guides.',
    );
  });

  test('fromJson refuses what is not a status', () {
    expect(ReadingGuideStatus.fromJson('x'), isNull);
    expect(ReadingGuideStatus.fromJson(<String, dynamic>{}), isNull);
    expect(ReadingGuideStatus.fromJson({'message': 'Bad gateway'}), isNull);
    expect(
      ReadingGuideStatus.fromJson({'canManage': 'yes', 'build': {}}),
      isNull,
    );
    final odd = _status({
      'canManage': false,
      'build': {'allowed': false},
      'job': {'phase': 3},
      'guide': 'nope',
    });
    expect(odd.job, isNull);
    expect(odd.hasGuide, isFalse);
  });

  test('an unknown job state reads as running', () {
    final s = _status(_job('thinking'));
    expect(s.job!.state, GuideJobState.running);
  });

  test('every server phase has a step and a line', () {
    const phases = [
      'text',
      'names',
      'merge',
      'review',
      'ties',
      'lines',
      'profiles',
      'summaries',
      'assemble',
    ];
    var last = 0;
    for (final p in phases) {
      final step = readingGuideStep(p);
      expect(step, inInclusiveRange(1, 5), reason: p);
      expect(step, greaterThanOrEqualTo(last), reason: p);
      last = step;
      final job = _status(_job('running', phase: p)).job!;
      expect(readingGuidePhaseLine(job), isNot('Building'), reason: p);
    }
  });

  test('the chapter never passes the total', () {
    final s = _status({
      'canManage': true,
      'build': {'allowed': false},
      'job': {
        'kind': 'build',
        'state': 'running',
        'phase': 'lines',
        'done': 38,
        'total': 38,
      },
    });
    expect(
      readingGuidePhaseLine(s.job!),
      'Writing descriptions, chapter 38 of 38',
    );
  });

  test('a reader sees Ready while a rebuild runs over a guide', () {
    final s = _status({
      'canManage': false,
      'build': {'allowed': false},
      'guide': {'builtAt': '2026-11-26T10:00:00Z', 'coverage': 1.0},
      'job': {'kind': 'rebuild', 'state': 'failed', 'phase': 'lines'},
    });
    expect(readingGuideHeader(s), 'Ready');
  });

  test('an out of date guide offers Update with its estimate', () {
    final s = _status({
      'canManage': true,
      'build': {'allowed': true},
      'guide': {'builtAt': '2026-11-26T10:00:00Z', 'outdated': true},
      'job': null,
      'estimate': {'minutes': 25},
      'updateEstimate': {'minutes': 6},
    });
    expect(s.updateAvailable, isTrue);
    expect(s.updateEstimateMinutes, 6);
    expect(readingGuideActions(s), (update: true, rebuild: true, delete: true));
  });

  test('changed models also offer Update', () {
    final s = _status({
      'canManage': true,
      'build': {'allowed': true},
      'guide': {'modelsChanged': true},
    });
    expect(s.updateAvailable, isTrue);
  });

  test('a current guide offers Rebuild and Delete only', () {
    final s = _status({
      'canManage': true,
      'build': {'allowed': true},
      'guide': {'outdated': false, 'modelsChanged': false},
    });
    expect(s.updateAvailable, isFalse);
    expect(readingGuideActions(s), (
      update: false,
      rebuild: true,
      delete: true,
    ));
  });

  test('a build the server blocks still lets a manager delete', () {
    final s = _status({
      'canManage': true,
      'build': {'allowed': false, 'reason': 'off'},
      'guide': {'outdated': true},
    });
    expect(readingGuideActions(s), (
      update: false,
      rebuild: false,
      delete: true,
    ));
  });

  test('a running job hides Update and Rebuild but keeps Delete', () {
    final s = _status({
      'canManage': true,
      'build': {'allowed': true},
      'guide': {'outdated': true},
      'job': {'kind': 'rebuild', 'state': 'running', 'phase': 'names'},
    });
    expect(readingGuideActions(s), (
      update: false,
      rebuild: false,
      delete: true,
    ));
  });

  test('readers and books without a guide get no actions', () {
    final reader = _status({
      'canManage': false,
      'build': {'allowed': false},
      'guide': {'outdated': true},
    });
    final none = _status({
      'canManage': true,
      'build': {'allowed': true},
    });
    const nothing = (update: false, rebuild: false, delete: false);
    expect(readingGuideActions(reader), nothing);
    expect(readingGuideActions(none), nothing);
  });

  test('a manager sees Update available in the header', () {
    final json = {
      'canManage': true,
      'build': {'allowed': true},
      'guide': {'outdated': true},
    };
    expect(
      readingGuideHeader(_status(json), chapterLabel: 'Ch 3'),
      'Update available',
    );
    expect(
      readingGuideHeader(
        _status({...json, 'canManage': false}),
        chapterLabel: 'Ch 3',
      ),
      'Ready · up to Ch 3',
    );
  });
}
