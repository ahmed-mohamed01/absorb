import 'package:flutter/material.dart';

import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/guide_chapters.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import 'constellations_linked_text.dart';

const _kNoChanges = 'No significant changes';
const _kYouAreHere = 'You are here';
const _kGoTo = 'Go to';

/// An entity's visible timeline as a sliver: a chapter label, the note with
/// name links and a jump per row ("No significant changes" with no jump
/// when the note is null), then the
/// reader's own unit marked "You are here" when [currentUnit] is known.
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
    final rows = timeline.length + (here == null ? 0 : 1);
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
          itemCount: rows,
          itemBuilder: (context, i) => i < timeline.length
              ? _entry(context, timeline[i])
              : _here(context, here!),
        ),
      ],
    );
  }

  Widget _entry(BuildContext context, ChronicleEntry entry) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = chronicleChapterLabel(guide, entry);
    final note = entry.note;
    return _Row(
      label: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: colors.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
      body: note == null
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
      trailing: note == null
          ? null
          : IconButton(
              tooltip: '$_kGoTo $label',
              visualDensity: VisualDensity.compact,
              color: colors.onSurfaceVariant,
              icon: const Icon(Icons.arrow_outward, size: 18),
              onPressed: () => onAskJump(entry.at),
            ),
    );
  }

  Widget _here(BuildContext context, ReaderUnit unit) {
    final theme = Theme.of(context);
    final accent = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w600,
    );
    return _Row(
      label: Text(
        unit.chapter ?? guideSectionChapter(guide, unit.readerS),
        style: accent,
      ),
      body: Text(_kYouAreHere, style: accent),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.body, this.trailing});

  final Widget label;
  final Widget body;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: SizedBox(width: 62, child: label),
            ),
            const SizedBox(width: 10),
            Expanded(child: body),
            SizedBox(width: 40, child: trailing),
          ],
        ),
      ),
    );
  }
}
