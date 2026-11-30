import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import 'constellations_list.dart';

/// How many of the newest summaries stay open; older ones fold.
const _kOpenSummaries = 3;
const _kYouAreHere = 'You are here';
const _kShowsOnceFinished = "This chapter's summary shows once you finish it.";

String _foldLabel(String? newestFoldedTitle, int n) => newestFoldedTitle == null
    ? 'Show $n earlier'
    : 'Show $newestFoldedTitle and earlier';

/// The Story tab: the reader's place, then the summaries up to the cut,
/// newest first.
class ConstellationsStory extends StatefulWidget {
  const ConstellationsStory({
    super.key,
    required this.guide,
    required this.view,
    required this.cut,
    this.controller,
  });

  final StoryGuide guide;
  final GuideView view;
  final ReaderCut cut;
  final ScrollController? controller;

  @override
  State<ConstellationsStory> createState() => _ConstellationsStoryState();
}

class _ConstellationsStoryState extends State<ConstellationsStory> {
  bool _unfolded = false;
  bool _currentHidden = false;

  @override
  void initState() {
    super.initState();
    _checkCurrentSummary();
  }

  @override
  void didUpdateWidget(ConstellationsStory old) {
    super.didUpdateWidget(old);
    if (old.view != widget.view ||
        old.guide != widget.guide ||
        old.cut != widget.cut)
      _checkCurrentSummary();
  }

  void _checkCurrentSummary() {
    final shown = widget.view.summaries.toSet();
    _currentHidden = widget.guide.summaries.any(
      (summary) =>
          summary.through.s == widget.cut.s && !shown.contains(summary),
    );
  }

  void _unfold() => setState(() => _unfolded = true);

  @override
  Widget build(BuildContext context) {
    final summaries = widget.view.summaries;
    final open = _unfolded
        ? summaries.length
        : math.min(summaries.length, _kOpenSummaries);
    final folded = summaries.length - open;
    // Newest first, so the sheet opens on where the reader is: You are here,
    // then the latest summaries, then the fold for the older ones.
    return ListView.builder(
      controller: widget.controller,
      primary: false,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: 1 + open + (folded > 0 ? 1 : 0),
      itemBuilder: (_, index) {
        if (index == 0) {
          return _TimelineEntry(
            label: [
              _kYouAreHere,
              ?constellationsSectionLabel(widget.guide, widget.cut.s),
            ].join(' · '),
            text: _currentHidden ? _kShowsOnceFinished : null,
            current: true,
            last: summaries.isEmpty,
          );
        }
        if (index > open) {
          final title = widget.guide
              .section(summaries[folded - 1].through.s)
              ?.title;
          return Padding(
            padding: const EdgeInsets.only(left: 32, top: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: _unfold,
                child: Text(_foldLabel(title, folded)),
              ),
            ),
          );
        }
        final summary = summaries[summaries.length - index];
        return _TimelineEntry(
          label: constellationsSectionLabel(widget.guide, summary.through.s),
          text: summary.text,
          current: false,
          last: index == open && folded == 0,
        );
      },
    );
  }
}

class _TimelineEntry extends StatelessWidget {
  const _TimelineEntry({
    required this.label,
    required this.text,
    required this.current,
    this.last = false,
  });

  final String? label;
  final String? text;
  final bool current;

  /// No line runs on below the oldest entry shown.
  final bool last;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dot = current ? cs.primary : cs.outline;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Container(
                  width: current ? 12 : 8,
                  height: current ? 12 : 8,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                if (!last)
                  Expanded(
                    child: Container(width: 2, color: cs.outlineVariant),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (label != null)
                    Text(
                      label!,
                      style: tt.labelMedium?.copyWith(
                        color: current ? cs.primary : cs.onSurfaceVariant,
                        fontWeight: current ? FontWeight.w700 : null,
                      ),
                    ),
                  if (text != null) ...[
                    if (label != null) const SizedBox(height: 4),
                    Text(
                      text!,
                      style: current
                          ? tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)
                          : tt.bodyMedium,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
