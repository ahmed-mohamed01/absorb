// Fork-owned: the Reading Guide card on a BookOrbit EPUB's book page, under
// Editions and collapsed like it. Its header says how the book's story guide
// stands; opened, it builds one, follows the build, retries a failed one, or
// shows the Story so far recap and opens the guide. Managers can also
// update, rebuild or delete a built guide. Hooked in from
// book_detail_redesign.dart. See FORK_NOTES.md.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/fork/reading_guide_controller.dart';
import '../../services/fork/reading_guide_status.dart';
import '../overlay_toast.dart';

export '../../services/fork/reading_guide_controller.dart'
    show ReadingGuideController, ReadingGuideSlot;

// New text stays plain until upstream takes it (FORK_NOTES rule 4).
const _kReadingGuide = 'Reading Guide';
const _kBlurb =
    'A Reading Guide lists the characters, places and ties in this book and '
    'recaps each chapter, cut at where you are so nothing ahead is spoiled.';
const _kBuild = 'Build Reading Guide';
String _stoppedAt(String phase) => 'Stopped at $phase';
const _kPrivacy =
    "The whole text goes to your server's AI. Your position and notes do not.";
const _kNoPermission =
    'No Reading Guide yet. Someone with permission to build Reading Guides '
    'can build one for this book.';
const _kBeingBuilt = 'Being built';
const _kReaderFailed =
    'The last build failed. Someone who can build Reading Guides can try '
    'again.';
const _kReaderPaused =
    'Paused. Someone who can build Reading Guides can resume it.';
const _kWaiting = 'Waiting to start';
const _kCancelBuild = 'Cancel build';
const _kTryAgain = 'Try again';
const _kDismiss = 'Dismiss';
const _kContinue = 'Continue';
const _kResume = 'Resume';
const _kOpenGuide = 'Open guide';
const _kUpdateAvailable = 'Update available';
const _kUpdateKeeps = 'Updating keeps fixes people have made.';
const _kUpdate = 'Update';
const _kRebuild = 'Rebuild from scratch';
const _kDelete = 'Delete';
const _kUpdateTitle = 'Update the Reading Guide?';
const _kUpdateBody = 'Only the parts improved since it was built are redone.';
const _kRebuildTitle = 'Rebuild the Reading Guide from scratch?';
const _kRebuildBody =
    'Replaces the guide for everyone who reads this book. Fixes made for '
    'everyone are kept.';
const _kRebuildAction = 'Rebuild';
const _kDeleteTitle = 'Delete the Reading Guide?';
const _kDeleteBody = 'Everyone who reads this book loses it.';
const _kDeleteCopies =
    'This also deletes any dependent copies of the guide from other editions.';
const _kDeleteCopy = 'This deletes the guide from this edition.';
const _kDeletePossibleCopies =
    'This may also delete dependent copies of the guide from other editions.';
const _kAffects = 'Affected edition';
const _kThisEdition = 'This edition';
const _kCheckActionFailed =
    'Could not verify which edition this action affects.';
const _kDeleteStops = 'The build in progress stops too.';
const _kDeleteKeep = 'Delete guide, keep fixes';
const _kDeleteAll = 'Delete guide and fixes';
const _kLeave = 'You can leave this page; Lectern tells you when it is ready.';
const _kConfirmTitle = 'Build a Reading Guide?';
const _kConfirmShared = 'Everyone who reads this book can use it.';
const _kCancel = 'Cancel';
const _kConfirmBuild = 'Build';

String _minutes(int m) => m == 1 ? 'About 1 minute' : 'About $m minutes';

String _withMinutes(String text, int? m) =>
    m == null ? text : '$text ${_minutes(m)}.';

String _editionBody(
  String body,
  GuideSource? source,
  int? fileId, {
  int? copies,
}) {
  final edition =
      source?.label ??
      (fileId == null ? _kThisEdition : '$_kThisEdition (file $fileId)');
  return [
    if (body.isNotEmpty) body,
    '$_kAffects · $edition',
    if (copies != null) 'Dependent copies: $copies',
  ].join('\n\n');
}

/// Asks before an Update or a Rebuild. True only for its action.
Future<bool> _confirmStart(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
}) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text(_kCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return go ?? false;
}

String _deleteDetails(ReadingGuideStatus status, int? fileId) {
  final copy = status.origin == GuideOrigin.copy;
  final mayDeleteCopies =
      copy && status.source == null && (status.copies ?? 0) > 0;
  final body = [
    copy ? _kDeleteCopy : _kDeleteBody,
    if (!copy) _kDeleteCopies,
    if (mayDeleteCopies) _kDeletePossibleCopies,
    if (status.job != null && status.source == null) _kDeleteStops,
  ].join(' ');
  return _editionBody(
    body,
    null,
    fileId,
    copies: !copy || mayDeleteCopies ? status.copies : null,
  );
}

/// Asks before a delete: true keeps the fixes made for everyone, false
/// deletes them too, null is Cancel.
Future<bool?> _confirmDelete(
  BuildContext context, {
  required ReadingGuideStatus status,
  required int? fileId,
}) {
  final cs = Theme.of(context).colorScheme;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text(_kDeleteTitle),
      content: Text(_deleteDetails(status, fileId)),
      actionsOverflowDirection: VerticalDirection.down,
      actions: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: cs.error,
                foregroundColor: cs.onError,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text(_kDeleteKeep),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: cs.error),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text(_kDeleteAll),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text(_kCancel),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Asks before a build, in the app's own dialog theme. True only for Build.
Future<bool> confirmReadingGuideBuild(
  BuildContext context, {
  int? minutes,
}) async {
  final body = minutes == null
      ? "Your server's AI reads the whole book once. $_kConfirmShared"
      : "Your server's AI reads the whole book once, in about $minutes "
            "minute${minutes == 1 ? '' : 's'}. $_kConfirmShared";
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text(_kConfirmTitle),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text(_kCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text(_kConfirmBuild),
        ),
      ],
    ),
  );
  return go ?? false;
}

class ReadingGuideCard extends StatefulWidget {
  const ReadingGuideCard({
    super.key,
    required this.controller,
    required this.storySoFar,
    required this.chapterLabel,
    required this.onOpenConstellations,
    this.fallback,
    this.offline = false,
  });

  final ReadingGuideController controller;

  /// The unframed Story so far card, or null when the reader has not started
  /// the book or has finished it.
  final Widget? storySoFar;
  final String? chapterLabel;
  final VoidCallback onOpenConstellations;

  /// Shown in the card's place while there is no card: no status yet, the
  /// server has no story guides, or this book can't have one. The book page
  /// passes its framed Story so far here so it never goes missing.
  final Widget? fallback;

  /// The Library is offline: nothing is sent and the buttons wait.
  final bool offline;

  @override
  State<ReadingGuideCard> createState() => _ReadingGuideCardState();
}

class _ReadingGuideCardState extends State<ReadingGuideCard>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  bool _expanded = false;
  bool _confirming = false;
  bool _routeVisible = true;

  // The book page is a plain ListView: kept alive, the card stays open and
  // its poll stays tied to a live card while scrolled out of view.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncVisibility();
    widget.controller
      ..addListener(_changed)
      ..online = !widget.offline
      ..ensureLoaded();
  }

  @override
  void didUpdateWidget(ReadingGuideCard old) {
    super.didUpdateWidget(old);
    widget.controller.online = !widget.offline;
    if (old.controller != widget.controller) {
      old.controller
        ..removeListener(_changed)
        ..visible = false;
      _syncVisibility();
      widget.controller
        ..addListener(_changed)
        ..ensureLoaded();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeVisible = TickerMode.of(context);
    _syncVisibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _syncVisibility();

  void _syncVisibility() {
    final state = WidgetsBinding.instance.lifecycleState;
    widget.controller.visible =
        _routeVisible && (state == null || state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller
      ..removeListener(_changed)
      ..visible = false;
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    final error = widget.controller.takeError();
    if (error != null) {
      showOverlayToast(context, error, icon: Icons.error_outline_rounded);
    }
  }

  Future<void> _startBuild() async {
    final c = widget.controller;
    final go = await confirmReadingGuideBuild(
      context,
      minutes: c.status?.estimateMinutes,
    );
    if (!go || !mounted) return;
    await c.build();
  }

  Future<void> _confirmAction<T>(
    bool Function(ReadingGuideStatus) allowed,
    Future<T?> Function(ReadingGuideStatus) confirm,
    Future<void> Function(T) run, {
    Object Function(ReadingGuideStatus)? confirmationTarget,
  }) async {
    final c = widget.controller;
    if (!c.canAct || _confirming) return;
    final target = confirmationTarget ?? (s) => s.actionTarget;
    _confirming = true;
    try {
      var status = await c.checkActionTarget();
      while (mounted && c == widget.controller) {
        if (status == null) {
          showOverlayToast(
            context,
            _kCheckActionFailed,
            icon: Icons.error_outline_rounded,
          );
          return;
        }
        if (!allowed(status)) return;
        final answer = await confirm(status);
        if (!mounted || c != widget.controller || answer == null) return;
        final fresh = await c.checkActionTarget();
        if (!mounted || c != widget.controller) return;
        if (fresh != null &&
            allowed(fresh) &&
            target(fresh) == target(status)) {
          await run(answer);
          return;
        }
        status = fresh;
      }
    } finally {
      _confirming = false;
    }
  }

  Future<void> _confirmChange({
    required bool Function(ReadingGuideStatus) allowed,
    required String title,
    required String action,
    required String Function(ReadingGuideStatus) body,
    required Future<void> Function() run,
  }) => _confirmAction<bool>(allowed, (s) async {
    final go = await _confirmStart(
      context,
      title: title,
      body: _editionBody(
        body(s),
        s.source,
        widget.controller.fileId,
        copies: s.copies,
      ),
      action: action,
    );
    return go ? true : null;
  }, (_) => run());

  Future<void> _jobAction(String label, {required bool retry}) {
    final c = widget.controller;
    return _confirmChange(
      allowed: (s) {
        final job = s.job;
        if (!s.canManage || job == null) return false;
        return switch (label) {
          _kDismiss => job.state == GuideJobState.failed,
          _kCancelBuild => job.state != GuideJobState.failed,
          _kContinue =>
            job.state == GuideJobState.paused &&
                job.reason == 'over-estimate' &&
                !job.waitingForQuota,
          _kResume =>
            job.state == GuideJobState.paused &&
                job.reason == 'user' &&
                !job.waitingForQuota,
          _ =>
            job.state == GuideJobState.failed ||
                (job.state == GuideJobState.paused &&
                    !job.waitingForQuota &&
                    job.reason != 'over-estimate' &&
                    job.reason != 'user'),
        };
      },
      title: '$label?',
      action: label,
      body: (_) => '',
      run: retry ? c.retry : c.cancel,
    );
  }

  Future<void> _update() => _confirmChange(
    allowed: (s) => readingGuideActions(s).update,
    title: _kUpdateTitle,
    action: _kUpdate,
    body: (s) => _withMinutes(_kUpdateBody, s.updateEstimateMinutes),
    run: widget.controller.update,
  );

  Future<void> _rebuild() => _confirmChange(
    allowed: (s) => readingGuideActions(s).rebuild,
    title: _kRebuildTitle,
    action: _kRebuildAction,
    body: (s) => _withMinutes(_kRebuildBody, s.estimateMinutes),
    run: widget.controller.rebuild,
  );

  Future<void> _delete() => _confirmAction<bool>(
    (s) => readingGuideActions(s).delete,
    (s) => _confirmDelete(context, status: s, fileId: widget.controller.fileId),
    (keep) => widget.controller.delete(keepFixes: keep),
    confirmationTarget: (s) => _deleteDetails(s, widget.controller.fileId),
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final status = widget.controller.status;
    if (status == null || !readingGuideCardShows(status)) {
      final fallback = widget.fallback;
      return fallback == null
          ? const SizedBox.shrink()
          : Padding(padding: const EdgeInsets.only(top: 16), child: fallback);
    }
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final muted = cs.onSurfaceVariant;
    final job = status.job;
    final failed = job?.state == GuideJobState.failed;
    final pct = job?.state == GuideJobState.running && status.canManage
        ? readingGuideOverallPercent(job!)
        : null;
    final still = MediaQuery.disableAnimationsOf(context);

    final card = Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(6, 8, 4, 8),
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.onSurface.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.only(
                left: 6,
                right: 4,
                top: 2,
                bottom: 2,
              ),
              child: Row(
                children: [
                  Text(
                    _kReadingGuide.toUpperCase(),
                    style: tt.labelSmall?.copyWith(
                      color: muted,
                      letterSpacing: 1,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      readingGuideHeader(
                        status,
                        chapterLabel: widget.chapterLabel,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: tt.labelSmall?.copyWith(
                        color: failed ? cs.error : muted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: still
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!_expanded && pct != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 8, 2),
              child: _bar(cs, pct / 100, height: 3),
            ),
          AnimatedSize(
            duration: still ? Duration.zero : const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 10, 4),
                    child: _body(context, status, cs, tt),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
    return Padding(padding: const EdgeInsets.only(top: 16), child: card);
  }

  Widget _bar(ColorScheme cs, double? value, {double height = 6}) => ClipRRect(
    borderRadius: BorderRadius.circular(height / 2),
    child: LinearProgressIndicator(
      value: value,
      minHeight: height,
      color: cs.primary,
      backgroundColor: cs.onSurface.withValues(alpha: 0.12),
    ),
  );

  Widget _body(
    BuildContext context,
    ReadingGuideStatus s,
    ColorScheme cs,
    TextTheme tt,
  ) {
    final c = widget.controller;
    final body = tt.bodyMedium?.copyWith(color: cs.onSurface, height: 1.4);
    final muted = tt.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
      height: 1.4,
    );
    final busy = !c.canAct;
    final job = s.job;
    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          children[i],
        ],
      ],
    );
    Widget buttons(List<Widget> children) =>
        Wrap(spacing: 8, runSpacing: 8, children: children);
    Widget tonal(String label, VoidCallback onTap) =>
        FilledButton.tonal(onPressed: busy ? null : onTap, child: Text(label));
    Widget outlined(String label, VoidCallback onTap) =>
        OutlinedButton(onPressed: busy ? null : onTap, child: Text(label));
    Widget text(String label, VoidCallback onTap) => TextButton(
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        foregroundColor: cs.onSurfaceVariant,
      ),
      onPressed: busy ? null : onTap,
      child: Text(label),
    );

    // The server keeps serving a built guide while a rebuild is queued,
    // running, paused or failed, so Story so far and Constellations stay.
    final ready = s.hasGuide ? _ready(s, cs, muted) : null;
    if (ready != null && (job == null || !s.canManage)) return ready;

    if (job != null && !s.canManage) {
      return Text(switch (job.state) {
        GuideJobState.failed => _kReaderFailed,
        GuideJobState.paused => _kReaderPaused,
        _ => '$_kBeingBuilt · ${readingGuidePhaseLine(job)}',
      }, style: body);
    }

    if (job != null) {
      final Widget section;
      switch (job.state) {
        case GuideJobState.queued:
          final p = job.position;
          section = column([
            Text(_kWaiting, style: body),
            if (p != null && p > 1)
              Text(
                p == 2 ? '1 book ahead' : '${p - 1} books ahead',
                style: muted,
              ),
            _bar(cs, 0),
            text(_kCancelBuild, () => _jobAction(_kCancelBuild, retry: false)),
          ]);
        case GuideJobState.running:
          final pct = readingGuidePercent(job);
          final step = readingGuideStep(job.phase);
          final left = job.minutesLeft;
          final parts = [
            if (step > 0) 'Step $step of 5',
            if (left != null) '${_minutes(left)} left.',
          ];
          final lead = parts.isEmpty ? '' : '${parts.join(' · ')} ';
          section = column([
            Text(
              readingGuidePhaseLine(job),
              style: body?.copyWith(fontWeight: FontWeight.w500),
            ),
            _bar(cs, pct == null ? null : pct / 100),
            if (step > 0) _steps(cs, step),
            Text('$lead$_kLeave', style: muted),
            text(_kCancelBuild, () => _jobAction(_kCancelBuild, retry: false)),
          ]);
        case GuideJobState.failed:
          section = column([
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline_rounded, size: 18, color: cs.error),
                const SizedBox(width: 8),
                Expanded(child: Text(readingGuideReasonText(job), style: body)),
              ],
            ),
            if (job.phase.isNotEmpty)
              Text(_stoppedAt(readingGuidePhaseLine(job)), style: muted),
            buttons([
              tonal(_kTryAgain, () => _jobAction(_kTryAgain, retry: true)),
              outlined(_kDismiss, () => _jobAction(_kDismiss, retry: false)),
            ]),
          ]);
        case GuideJobState.paused:
          final actions = switch (job.reason) {
            _ when job.waitingForQuota => [
              outlined(
                _kCancelBuild,
                () => _jobAction(_kCancelBuild, retry: false),
              ),
            ],
            'over-estimate' => [
              tonal(_kContinue, () => _jobAction(_kContinue, retry: true)),
              outlined(
                _kCancelBuild,
                () => _jobAction(_kCancelBuild, retry: false),
              ),
            ],
            'user' => [
              tonal(_kResume, () => _jobAction(_kResume, retry: true)),
              outlined(
                _kCancelBuild,
                () => _jobAction(_kCancelBuild, retry: false),
              ),
            ],
            _ => [tonal(_kTryAgain, () => _jobAction(_kTryAgain, retry: true))],
          };
          section = column([
            Text(readingGuideReasonText(job), style: body),
            buttons(actions),
          ]);
      }
      return ready == null ? section : column([section, ready]);
    }

    if (!s.canManage) return Text(_kNoPermission, style: body);
    if (s.buildReason == 'checking')
      return Text(readingGuideHeader(s), style: muted);

    final minutes = s.estimateMinutes;
    return column([
      Text(_kBlurb, style: body),
      Row(
        children: [
          tonal(_kBuild, _startBuild),
          if (minutes != null) ...[
            const SizedBox(width: 12),
            Text(_minutes(minutes), style: muted),
          ],
        ],
      ),
      Text(_kPrivacy, style: muted),
    ]);
  }

  /// Story so far and Open guide, for a built guide, with a manager's
  /// Update, Rebuild and Delete.
  Widget _ready(ReadingGuideStatus s, ColorScheme cs, TextStyle? muted) {
    final tt = Theme.of(context).textTheme;
    final busy = !widget.controller.canAct;
    final actions = readingGuideActions(s);
    final open = TextButton(
      style: TextButton.styleFrom(foregroundColor: cs.primary),
      onPressed: widget.onOpenConstellations,
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_kOpenGuide),
          SizedBox(width: 2),
          Icon(Icons.chevron_right_rounded, size: 18),
        ],
      ),
    );
    Widget quiet(String label, Color color, VoidCallback onTap) => TextButton(
      style: TextButton.styleFrom(
        foregroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      onPressed: busy ? null : onTap,
      child: Text(label),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (actions.update) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: cs.primary.withValues(alpha: 0.2)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _kUpdateAvailable,
                        style: tt.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        _withMinutes(_kUpdateKeeps, s.updateEstimateMinutes),
                        style: muted,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: busy ? null : _update,
                  child: const Text(_kUpdate),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (widget.storySoFar != null) ...[
          widget.storySoFar!,
          const SizedBox(height: 10),
        ],
        if (s.provenance case final provenance?) Text(provenance, style: muted),
        Row(
          children: [
            Expanded(child: Text(readingGuideBuiltLine(s), style: muted)),
            open,
          ],
        ),
        if (actions.rebuild || actions.delete)
          Transform.translate(
            offset: const Offset(-8, 0),
            child: Wrap(
              spacing: 4,
              children: [
                if (actions.rebuild) quiet(_kRebuild, cs.primary, _rebuild),
                if (actions.delete) quiet(_kDelete, cs.error, _delete),
              ],
            ),
          ),
      ],
    );
  }

  Widget _steps(ColorScheme cs, int step) => Row(
    children: [
      for (var i = 1; i <= 5; i++) ...[
        if (i > 1) const SizedBox(width: 4),
        Expanded(
          child: Container(
            height: 3,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              color: i < step
                  ? cs.primary.withValues(alpha: 0.6)
                  : i == step
                  ? cs.primary
                  : cs.onSurface.withValues(alpha: 0.12),
            ),
          ),
        ),
      ],
    ],
  );
}
