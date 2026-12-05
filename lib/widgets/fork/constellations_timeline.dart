import 'package:flutter/material.dart';

import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/guide_chapters.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import 'constellations_linked_text.dart';

const _kNoChanges = 'No significant changes';
const _kYouAreHere = 'You are here';
const _kGoTo = 'Go to';

/// One chapter of the timeline: its label and the entries read in it.
typedef TimelineChapter = ({String label, List<ChronicleEntry> entries});

/// [timeline] in chapters, in order: entries next to each other with the
/// same label share one. A chapter with a note drops its no-change entries;
/// one with only those keeps one, so the chapter still says nothing changed.
List<TimelineChapter> timelineChapters(
  List<ChronicleEntry> timeline,
  String Function(ChronicleEntry entry) labelOf,
) {
  final chapters = <TimelineChapter>[];
  for (final entry in timeline) {
    final label = labelOf(entry);
    if (chapters.isEmpty || chapters.last.label != label) {
      chapters.add((label: label, entries: [entry]));
    } else {
      chapters.last.entries.add(entry);
    }
  }
  return [
    for (final chapter in chapters)
      if (chapter.entries.any((e) => e.note != null))
        (
          label: chapter.label,
          entries: [
            for (final e in chapter.entries)
              if (e.note != null) e,
          ],
        )
      else
        (label: chapter.label, entries: [chapter.entries.first]),
  ];
}

/// An entity's visible timeline as a sliver: each chapter a heading with
/// what happened in it beneath, a note with name links and a jump each
/// ("No significant changes" with no jump when nothing did), then the
/// reader's own unit marked "You are here" when [currentUnit] is known,
/// under its chapter's heading.
class ConstellationsTimeline extends StatelessWidget {
  const ConstellationsTimeline({
    super.key,
    required this.title,
    required this.guide,
    required this.view,
    required this.entityKey,
    required this.timeline,
    required this.currentUnit,
    required this.onAskJump,
    required this.onOpenEntity,
    this.coverageNote,
  });

  final String title;
  final StoryGuide guide;
  final GuideView view;
  final String entityKey;
  final List<ChronicleEntry> timeline;
  final ReaderUnit? currentUnit;
  final void Function(GuideAnchor at) onAskJump;
  final void Function(String entityKey) onOpenEntity;

  /// One quiet line under the title when the reader is past what Book
  /// Knowledge covers.
  final String? coverageNote;

  @override
  Widget build(BuildContext context) {
    final here = currentUnit;
    final hereLabel = here == null
        ? null
        : here.chapter ?? guideSectionChapter(guide, here.readerS);
    final chapters = timelineChapters(
      timeline,
      (entry) => chronicleChapterLabel(guide, entry),
    );
    // You are here joins its chapter when the last one is it.
    final hereJoins =
        hereLabel != null &&
        chapters.isNotEmpty &&
        chapters.last.label == hereLabel;
    final count = chapters.length + (hereLabel == null || hereJoins ? 0 : 1);
    final theme = Theme.of(context);
    final note = coverageNote;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 24, bottom: 4),
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
        ),
        if (note != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                note,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        SliverList.builder(
          itemCount: count,
          itemBuilder: (context, i) {
            if (i == chapters.length) {
              return _chapter(context, hereLabel!, const [], here: true);
            }
            final chapter = chapters[i];
            final last = i == chapters.length - 1;
            return _chapter(
              context,
              chapter.label,
              chapter.entries,
              here: last && hereJoins,
            );
          },
        ),
      ],
    );
  }

  Widget _chapter(
    BuildContext context,
    String label,
    List<ChronicleEntry> entries, {
    required bool here,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = theme.textTheme.labelLarge?.copyWith(
      color: colors.primary,
      fontWeight: FontWeight.w600,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: here && entries.isEmpty
                  ? accent
                  : theme.textTheme.labelLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
            ),
            for (final entry in entries) _entry(context, entry, label),
            if (here)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Text(_kYouAreHere, style: accent),
              ),
          ],
        ),
      ),
    );
  }

  Widget _entry(BuildContext context, ChronicleEntry entry, String label) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final note = entry.note;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: note == null
                ? Text(
                    _kNoChanges,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontStyle: FontStyle.italic,
                    ),
                  )
                : ConstellationsLinkedText(
                    text: note,
                    view: view,
                    selfKey: entityKey,
                    style: theme.textTheme.bodyMedium,
                    onOpenEntity: onOpenEntity,
                  ),
          ),
        ),
        SizedBox(
          width: 40,
          child: note == null
              ? null
              : IconButton(
                  tooltip: '$_kGoTo $label',
                  visualDensity: VisualDensity.compact,
                  color: colors.onSurfaceVariant,
                  icon: const Icon(Icons.arrow_outward, size: 18),
                  onPressed: () => onAskJump(entry.at),
                ),
        ),
      ],
    );
  }
}
