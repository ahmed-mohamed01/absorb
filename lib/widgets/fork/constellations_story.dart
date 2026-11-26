import 'package:flutter/material.dart';

import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import 'constellations_list.dart';

/// How many of the newest summaries stay open; older ones fold.
const _kOpenSummaries = 3;
const _kYouAreHere = 'You are here';
const _kShowsOnceFinished = "This chapter's summary shows once you finish it.";

String _foldLabel(String? lastFoldedTitle, int n) =>
    lastFoldedTitle == null ? 'Show $n earlier' : 'Show up to $lastFoldedTitle';

/// The Story tab: summaries up to the cut, oldest first, ending at the
/// reader's place.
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
    final folded = _unfolded
        ? 0
        : (summaries.length - _kOpenSummaries).clamp(0, summaries.length);
    final hasFold = folded > 0;
    final foldRows = hasFold ? 1 : 0;
    final summaryEnd = foldRows + summaries.length - folded;
    return ListView.builder(
      controller: widget.controller,
      primary: false,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: summaryEnd + 1,
      itemBuilder: (_, index) {
        if (hasFold && index == 0) {
          final title = widget.guide
              .section(summaries[folded - 1].through.s)
              ?.title;
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: _unfold,
                child: Text(_foldLabel(title, folded)),
              ),
            ),
          );
        }
        if (index == summaryEnd) {
          return _TimelineEntry(
            label: [
              _kYouAreHere,
              ?constellationsSectionLabel(widget.guide, widget.cut.s),
            ].join(' · '),
            text: _currentHidden ? _kShowsOnceFinished : null,
            current: true,
          );
        }
        final summary = summaries[folded + index - foldRows];
        return _TimelineEntry(
          label: constellationsSectionLabel(widget.guide, summary.through.s),
          text: summary.text,
          current: false,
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
  });

  final String? label;
  final String? text;
  final bool current;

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
                if (!current)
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
