// Fork-owned: the From book part of the Define sheet, the story guide's entry
// for a looked-up word as far as the reader has read. See FORK_NOTES.md.
library;

import 'package:flutter/material.dart';

import '../../services/fork/folded_list.dart';
import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/display_text.dart';
import '../../services/fork/story_guide_cut.dart';
import 'constellations_entity.dart';

// What the reader's guide links part needs, through the one import hook.
export '../../services/fork/chronicle_cut.dart' show cutChronicle;
export '../../services/fork/guide_link_prefs.dart';
export '../../services/fork/guide_links.dart';
export '../../services/fork/guide_links_script.dart';
export '../../services/fork/story_guide_cut.dart'
    show GuideCut, GuideView, cutGuide;

const _fromBook = 'From book';
const _also = 'Also';

/// The first [kNamesShown] other names and how many more, as BookOrbit's
/// compact cards show them.
String _foldedAlso(Set<String> aliases) {
  final all = aliases.toList();
  final shown = foldedList(all, kNamesShown);
  final hidden = all.length - shown.length;
  return [
    '$_also ${shown.join(', ')}',
    if (hidden > 0) moreNamesLabel(hidden),
  ].join(' ');
}

const _now = 'Now';
const _openCharacter = 'Open character page';
const _openInGuide = 'Open in guide';

/// The dictionary [sheet] with [footer] pinned under it, outside its scroll,
/// so the footer holds still while the definition loads above it. The sheet
/// keeps its own height cap; the footer takes the bottom safe area.
Widget forkWithFromBook(Widget sheet, Widget? footer) {
  if (footer == null) return sheet;
  return Builder(
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: sheet,
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: footer,
          ),
        ),
      ],
    ),
  );
}

/// The entry [entityKey] at the cut: kind and other names, name, what it is
/// (and, for a character, where they are now), and a button that opens it.
class GuideFromBook extends StatelessWidget {
  const GuideFromBook({
    super.key,
    required this.view,
    required this.entityKey,
    required this.chronicle,
    required this.onOpen,
  });

  final GuideView view;
  final String entityKey;
  final ChronicleView? chronicle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final entity = view.byKey[entityKey];
    if (entity == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final person = entity.kind == 'character';
    final summary = guideEntrySummary(view, entityKey, chronicle)!;
    final aliases = summary.aliases;
    final about = summary.about;
    final now = person ? summary.now : null;
    final muted = tt.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: cs.outlineVariant),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(Icons.menu_book_outlined, size: 16, color: cs.primary),
              const SizedBox(width: 6),
              Text(
                _fromBook,
                style: tt.labelLarge?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              border: Border.all(color: cs.onSurface.withValues(alpha: 0.26)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  [
                    summary.kind,
                    if (aliases.isNotEmpty) _foldedAlso(aliases),
                  ].join(' · '),
                  style: muted,
                ),
                const SizedBox(height: 2),
                Text(
                  entity.label,
                  style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (about != null) ...[
                  const SizedBox(height: 8),
                  Text(about, style: tt.bodyMedium),
                ],
                if (now != null) ...[
                  const SizedBox(height: 8),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$_now  ',
                          style: TextStyle(
                            color: cs.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(text: tidyLine(now)),
                      ],
                    ),
                    style: tt.bodyMedium,
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: onOpen,
                  child: Text(person ? _openCharacter : _openInGuide),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
