// Fork-owned: BookOrbit's story guide status (GET /books/:id/story-guide) as
// Absorb's Reading Guide sees it, and the words the book page shows for it.
// Pure Dart so it can be unit tested. See FORK_NOTES.md.
library;

import 'dart:math' as math;

import 'package:intl/intl.dart';

// New text stays plain until upstream takes it (FORK_NOTES rule 4).
const _kNotBuilt = 'Not built yet';
const _kChecking = 'Checking this book';
const _kBuilding = 'Building';
const _kBeingBuilt = 'Being built';
const _kWaiting = 'Waiting to start';
const _kPaused = 'Paused';
const _kFailed = 'Build failed';
const _kReady = 'Ready';
const _kUpdateAvailable = 'Update available';

const _kQuotaWait = 'Waiting for the AI quota';
const _kQuotaFailed = 'The AI quota was used up.';
const _kQuotaReset = 'Quota resets';
const _kQuotaCheck = 'Next check';
const _kCopiedGuide = 'Copied guide';
const _kCopiedFrom = 'Copied from';
const _kImportedGuide = 'Imported guide';
const _kSourceEdition = 'source edition';
const _kSourceFile = 'file';

enum GuideOrigin { copy, import }

class GuideSource {
  const GuideSource({
    required this.bookId,
    required this.fileId,
    this.title,
    this.format,
  });

  final int bookId;
  final int fileId;
  final String? title;
  final String? format;

  String get label {
    final edition = title?.trim();
    final name = edition == null || edition.isEmpty ? _kSourceEdition : edition;
    final type = format?.trim();
    return '$name (${type == null || type.isEmpty ? '' : '${type.toUpperCase()} · '}$_kSourceFile $fileId)';
  }

  static GuideSource? fromJson(Object? json) {
    if (json is! Map) return null;
    final bookId = _int(json['bookId']);
    final fileId = _int(json['fileId']);
    if (bookId == null || fileId == null) return null;
    return GuideSource(
      bookId: bookId,
      fileId: fileId,
      title: _str(json['title']),
      format: _str(json['format']),
    );
  }
}

class GuideQuota {
  const GuideQuota({this.until, required this.known});

  final DateTime? until;
  final bool known;

  factory GuideQuota.fromJson(Object? json) => GuideQuota(
    until: json is Map ? DateTime.tryParse(_str(json['until']) ?? '') : null,
    known: json is Map && json['known'] == true,
  );
}

enum GuideJobState { queued, running, paused, failed }

class GuideJob {
  const GuideJob({
    required this.kind,
    required this.state,
    required this.phase,
    this.reason,
    this.quota,
    this.position,
    this.done,
    this.total,
    this.minutesLeft,
  });

  final String kind;
  final GuideJobState state;
  final String phase;
  final String? reason;
  final GuideQuota? quota;

  bool get waitingForQuota => state == GuideJobState.paused && quota != null;
  final int? position;
  final int? done;
  final int? total;
  final int? minutesLeft;

  static GuideJob? fromJson(Object? json) {
    if (json is! Map) return null;
    final state = switch (json['state']) {
      'queued' => GuideJobState.queued,
      'running' => GuideJobState.running,
      'paused' => GuideJobState.paused,
      'failed' => GuideJobState.failed,
      // A state a newer server added: still a job, so no Build button.
      String() => GuideJobState.running,
      _ => null,
    };
    if (state == null) return null;
    return GuideJob(
      kind: _str(json['kind']) ?? 'build',
      state: state,
      phase: _str(json['phase']) ?? '',
      reason: _str(json['reason']),
      quota: json.containsKey('quota')
          ? GuideQuota.fromJson(json['quota'])
          : null,
      position: _int(json['position']),
      done: _int(json['done']),
      total: _int(json['total']),
      minutesLeft: _int(json['minutesLeft']),
    );
  }
}

class ReadingGuideStatus {
  const ReadingGuideStatus({
    required this.canManage,
    required this.buildAllowed,
    this.buildReason,
    this.builtAt,
    this.coverage,
    this.job,
    this.estimateMinutes,
    this.hasGuide = false,
    this.origin,
    this.source,
    this.copies,
    this.updateAvailable = false,
    this.updateEstimateMinutes,
  });

  final bool canManage;
  final bool buildAllowed;
  final String? buildReason;
  final DateTime? builtAt;
  final double? coverage;
  final GuideJob? job;
  final int? estimateMinutes;
  final bool hasGuide;
  final GuideOrigin? origin;
  final GuideSource? source;
  final int? copies;

  ({GuideOrigin? origin, int? bookId, int? fileId, String? label, int? copies})
  get actionTarget => (
    origin: origin,
    bookId: source?.bookId,
    fileId: source?.fileId,
    label: source?.label,
    copies: copies,
  );

  String? get provenance => switch (origin) {
    GuideOrigin.import => _kImportedGuide,
    GuideOrigin.copy =>
      source == null ? _kCopiedGuide : '$_kCopiedFrom ${source!.label}',
    null => null,
  };

  /// The guide was built by an older pipeline or other models, so Update
  /// redoes only what has improved, keeping fixes.
  final bool updateAvailable;
  final int? updateEstimateMinutes;

  /// Null unless it looks like the server's status, so a proxy's error page
  /// or an empty body never replaces a good one.
  static ReadingGuideStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    final build = json['build'];
    if (json['canManage'] is! bool || build is! Map) return null;
    final guide = json['guide'];
    final estimate = json['estimate'];
    final updateEstimate = json['updateEstimate'];
    final hasGuide = guide is Map;
    final rawOrigin = hasGuide ? guide['origin'] : null;
    final origin = switch (rawOrigin) {
      'copy' => GuideOrigin.copy,
      'import' => GuideOrigin.import,
      _ => null,
    };
    final rawSource = hasGuide ? guide['source'] : null;
    final source = GuideSource.fromJson(rawSource);
    if ((rawOrigin != null && origin == null) ||
        (rawSource != null && source == null)) {
      return null;
    }
    return ReadingGuideStatus(
      canManage: json['canManage'] == true,
      buildAllowed: build['allowed'] == true,
      buildReason: _str(build['reason']),
      hasGuide: hasGuide,
      origin: origin,
      source: source,
      copies: hasGuide ? _int(guide['copies']) : null,
      builtAt: hasGuide
          ? DateTime.tryParse(_str(guide['builtAt']) ?? '')
          : null,
      coverage: hasGuide ? _num(guide['coverage']) : null,
      job: GuideJob.fromJson(json['job']),
      estimateMinutes: estimate is Map ? _int(estimate['minutes']) : null,
      updateAvailable:
          hasGuide &&
          (guide['outdated'] == true || guide['modelsChanged'] == true),
      updateEstimateMinutes: updateEstimate is Map
          ? _int(updateEstimate['minutes'])
          : null,
    );
  }
}

String? _str(Object? v) => v is String ? v : null;
int? _int(Object? v) => v is num ? v.round() : null;
double? _num(Object? v) => v is num ? v.toDouble() : null;

/// False only when a builder could build yet the server says this book
/// can't be (too short, no text file, the feature off...), with nothing
/// built or building: a Build button there would only fail.
bool readingGuideCardShows(ReadingGuideStatus s) {
  if (s.hasGuide || s.job != null) return true;
  if (!s.canManage || s.buildAllowed) return true;
  return s.buildReason == 'checking';
}

typedef ReadingGuideActions = ({bool update, bool rebuild, bool delete});

/// What a manager can do to a built guide, as BookOrbit's web menu offers
/// it: Update only when out of date, Rebuild whenever a build is allowed,
/// Delete whenever there is a guide. A running job leaves only Delete.
ReadingGuideActions readingGuideActions(ReadingGuideStatus s) {
  if (!s.canManage || !s.hasGuide) {
    return (update: false, rebuild: false, delete: false);
  }
  final canStart = s.buildAllowed && s.job == null;
  return (
    update: canStart && s.updateAvailable,
    rebuild: canStart,
    delete: true,
  );
}

int? readingGuidePercent(GuideJob job) {
  final done = job.done;
  final total = job.total;
  if (done == null || total == null || total <= 0) return null;
  return (done / total * 100).round().clamp(0, 100);
}

/// The step of the five the web app shows that a server phase belongs to,
/// as BookOrbit's story-guide-presentation.ts groups them; 0 when unknown.
int readingGuideStep(String phase) => switch (phase) {
  'text' => 1,
  'names' || 'merge' => 2,
  'review' || 'ties' => 3,
  'lines' || 'profiles' || 'summaries' => 4,
  'assemble' => 5,
  _ => 0,
};

/// The whole build's share done, for the header and the collapsed bar: the
/// server's done and total restart with every phase.
int? readingGuideOverallPercent(GuideJob job) {
  final step = readingGuideStep(job.phase);
  final part = readingGuidePercent(job);
  if (step == 0 || part == null) return null;
  return (((step - 1) + part / 100) / 5 * 100).round().clamp(0, 100);
}

String? _chapterOf(GuideJob job) {
  final done = job.done;
  final total = job.total;
  if (done == null || total == null || total <= 0) return null;
  return 'chapter ${math.min(math.max(done + 1, 1), total)} of $total';
}

String readingGuidePhaseLine(GuideJob job) {
  final chapter = _chapterOf(job);
  return switch (job.phase) {
    'text' => 'Reading the book',
    'names' => 'Finding names',
    'merge' => 'Joining names',
    'review' => "Checking who's who",
    'ties' => 'Finding ties',
    'lines' ||
    'profiles' when chapter != null => 'Writing descriptions, $chapter',
    'lines' || 'profiles' => 'Writing descriptions',
    'summaries' when chapter != null => 'Summarizing, $chapter',
    'summaries' => 'Summarizing chapters',
    'assemble' => 'Finishing up',
    _ => _kBuilding,
  };
}

String _ahead(int position) {
  final n = position - 1;
  return n == 1 ? 'Waiting · 1 book ahead' : 'Waiting · $n books ahead';
}

/// The collapsed card's status, right of "READING GUIDE".
String readingGuideHeader(ReadingGuideStatus s, {String? chapterLabel}) {
  final job = s.job;
  // Readers see the guide they can use, not someone's rebuild of it.
  if (job != null && !(s.hasGuide && !s.canManage)) {
    switch (job.state) {
      case GuideJobState.queued:
        final p = job.position;
        return p != null && p > 1 ? _ahead(p) : _kWaiting;
      case GuideJobState.running:
        if (!s.canManage) return _kBeingBuilt;
        final pct = readingGuideOverallPercent(job);
        return pct == null ? _kBuilding : '$_kBuilding · $pct%';
      case GuideJobState.paused:
        return job.waitingForQuota ? _kQuotaWait : _kPaused;
      case GuideJobState.failed:
        return _kFailed;
    }
  }
  if (readingGuideActions(s).update) return _kUpdateAvailable;
  if (s.hasGuide) {
    return chapterLabel == null ? _kReady : '$_kReady · up to $chapterLabel';
  }
  if (s.buildReason == 'checking') return _kChecking;
  return _kNotBuilt;
}

const _failures = {
  'low-coverage':
      'The AI provider refused too much of this book. A different model may work.',
  'requester':
      'The person who started this build can no longer build Reading Guides.',
  'source-changed': "This book's file changed during the build.",
  'unreadable': "This book's file couldn't be read.",
};
const _failureFallback = "The Reading Guide couldn't be built.";

const _pauses = {
  'budget': "Paused: this month's AI budget is used up.",
  'over-estimate': 'Paused: this build is costing more than expected.',
  'provider-auth': "Paused: the AI provider didn't accept the key.",
  'provider-down':
      "Paused: the AI provider isn't responding. It'll keep trying.",
  'model-missing': 'Paused: the AI model is no longer available.',
  'slot-empty': 'Paused: no AI model is chosen for Reading Guides.',
  'off': 'Paused: Reading Guides were turned off on this server.',
  'user': 'Paused. It waits until someone resumes it.',
};
const _pauseFallback = 'Paused.';

/// Why a failed or paused build stopped, in the web app's words.
String readingGuideReasonText(GuideJob job) {
  final quota = job.quota;
  if (quota != null) {
    if (!job.waitingForQuota) return _kQuotaFailed;
    final until = quota.until?.toLocal();
    if (until == null) return _kQuotaWait;
    final label = quota.known ? _kQuotaReset : _kQuotaCheck;
    return '$_kQuotaWait. $label ${DateFormat.MMMd().add_jm().format(until)}.';
  }
  return job.state == GuideJobState.paused
      ? _pauses[job.reason] ?? _pauseFallback
      : _failures[job.reason] ?? _failureFallback;
}

String readingGuideBuiltLine(ReadingGuideStatus s) {
  final at = s.builtAt;
  final date = at == null ? null : DateFormat.MMMd().format(at.toLocal());
  final cover = s.coverage;
  final share = cover == null || cover >= 0.995
      ? 'whole book'
      : '${(cover * 100).round()}% of the book';
  return date == null ? 'Built · $share' : 'Built $date · $share';
}
