import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/fork/story_recap.dart';

export '../../services/fork/story_recap.dart' show StoryRecap, StoryRecapStore;
// The book page reaches the Reading Guide through this file's import, so
// book_detail_sheet.dart needs no new line.
export '../../services/fork/constellations_open_request.dart';
export 'constellations_from_page.dart' show openConstellationsFromPage;
export 'reading_guide_card.dart';

// New text stays plain until upstream takes it (FORK_NOTES rule 4).
const _kStorySoFar = 'Story so far';
const _kPreviously = 'Previously';
const _kWhereYouStopped = 'Where you stopped';
const _kShowEarlier = 'Show earlier chapters';
const _kTryAgain = 'Try again';
const _kOffline = 'Offline';
String _kChapterAt(String chapter, double percent) =>
    '$chapter · ${percent.floor()}%';

/// Chapter summaries up to the saved ebook position and a recap of the pages
/// just before it, styled like the "Your reading" card.
class StorySoFarCard extends StatefulWidget {
  const StorySoFarCard({
    super.key,
    required this.cfi,
    required this.watch,
    required this.offline,
    this.framed = true,
    this.guideChanges,
  });

  final String cfi;
  final Stream<StoryRecap> Function(String cfi, {bool full}) watch;
  final Stream<void>? guideChanges;
  final bool offline;

  /// False inside another card (the Reading Guide card): no frame of its own,
  /// and a "Story so far" subheading in place of the small caps label.
  final bool framed;

  @override
  State<StorySoFarCard> createState() => _StorySoFarCardState();
}

class _StorySoFarCardState extends State<StorySoFarCard> {
  StreamSubscription<StoryRecap>? _subscription;
  StreamSubscription<void>? _guideChanges;
  StoryRecap? _recap;
  bool _showEarlier = false;
  (String, bool)? _watching;

  @override
  void initState() {
    super.initState();
    _watchGuide();
  }

  void _watchGuide() {
    unawaited(_guideChanges?.cancel());
    _guideChanges = widget.guideChanges?.listen((_) {
      if (!mounted) return;
      setState(() => _watchPosition(reload: true));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watchPosition();
  }

  @override
  void didUpdateWidget(StorySoFarCard old) {
    super.didUpdateWidget(old);
    if (old.guideChanges != widget.guideChanges) _watchGuide();
    _watchPosition();
  }

  void _watchPosition({bool reload = false}) {
    final visible = TickerMode.of(context);
    final position = (widget.cfi, widget.offline);
    if (_watching == position && !reload) return;
    _subscription?.cancel();
    _subscription = null;
    _watching = null;
    _recap = null;
    if (!visible) return;
    _watching = position;
    _listen(widget.watch(widget.cfi));
  }

  @override
  void dispose() {
    _subscription?.cancel();
    unawaited(_guideChanges?.cancel());
    super.dispose();
  }

  void _listen(Stream<StoryRecap> stream) {
    _subscription?.cancel();
    _subscription = stream.listen((recap) {
      if (mounted) setState(() => _recap = recap);
    });
  }

  void _retry() {
    final recap = _recap;
    if (recap == null) return;
    setState(() => _recap = recap.withStop(StoryRecapStop.loading));
    _listen(widget.watch(widget.cfi, full: true));
  }

  void _toggleEarlier() => setState(() => _showEarlier = true);

  @override
  Widget build(BuildContext context) {
    final recap = _recap;
    final stop = recap?.stop;
    final answering =
        stop != null && (stop.answered || stop.state == 'loading');
    if (recap == null || (recap.previously.isEmpty && !answering)) {
      return const SizedBox.shrink();
    }
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final small = tt.labelSmall?.copyWith(
      fontSize: 10,
      letterSpacing: 1,
      fontWeight: FontWeight.w600,
      color: cs.onSurfaceVariant,
    );
    final subheading = tt.labelLarge?.copyWith(
      fontWeight: FontWeight.w700,
      color: cs.onSurface,
    );
    final body = tt.bodyMedium?.copyWith(color: cs.onSurface, height: 1.4);
    final muted = tt.labelSmall?.copyWith(color: cs.onSurfaceVariant);

    final previously = recap.previously;
    final folded = previously.length > 2 && !_showEarlier;
    final shown = folded
        ? previously.sublist(previously.length - 2)
        : previously;
    final canRetry = stop!.state == 'failed' && !widget.offline;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            widget.framed
                ? Text(_kStorySoFar.toUpperCase(), style: small)
                : Text(
                    _kStorySoFar,
                    style: tt.titleSmall?.copyWith(color: cs.onSurface),
                  ),
            const Spacer(),
            if (widget.offline) Text(_kOffline, style: muted),
          ],
        ),
        if (previously.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(_kPreviously, style: subheading),
          if (folded)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  foregroundColor: cs.primary,
                ),
                onPressed: _toggleEarlier,
                child: const Text(_kShowEarlier),
              ),
            ),
          for (final summary in shown)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (summary.title != null) Text(summary.title!, style: muted),
                  Text(summary.text, style: body),
                ],
              ),
            ),
        ],
        if (answering) ...[
          const SizedBox(height: 14),
          Text(_kWhereYouStopped, style: subheading),
          const SizedBox(height: 6),
          if (stop.answered) ...[
            Text(stop.text!, style: body),
            if (_chapterLine(recap) case final line?) ...[
              const SizedBox(height: 6),
              Text(line, style: muted),
            ],
          ] else
            _placeholder(cs, body),
        ] else if (canRetry) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                foregroundColor: cs.onSurfaceVariant,
              ),
              onPressed: _retry,
              child: const Text(_kTryAgain),
            ),
          ),
        ],
      ],
    );
    if (!widget.framed) return content;
    return Container(
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.onSurface.withValues(alpha: 0.08)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: content,
    );
  }

  String? _chapterLine(StoryRecap recap) {
    final percent = recap.percentage;
    if (percent == null) return null;
    final chapter = recap.chapterTitle;
    return chapter == null
        ? '${percent.floor()}%'
        : _kChapterAt(chapter, percent);
  }

  // One line of text height, so the answer does not push the page down
  // further than this when it lands.
  Widget _placeholder(ColorScheme cs, TextStyle? body) {
    final height = (body?.fontSize ?? 14) * (body?.height ?? 1.4);
    return Align(
      key: const ValueKey('story-so-far-loading'),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: 0.7,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: cs.onSurface.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      ),
    );
  }
}
