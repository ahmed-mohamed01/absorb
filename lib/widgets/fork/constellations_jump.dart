import 'package:flutter/material.dart';

import '../../services/fork/guide_chapters.dart';
import '../../services/fork/story_guide_model.dart';
import 'constellations_session.dart';

const _kCancel = 'Cancel';
const _kGo = 'Go';
const _kClose = 'Close';

final _labelTail = RegExp('^[\\s:.\\-\u2013\u2014]*');
final _titleEnd = RegExp(r'[\s.!?]+$');

int _percent(double progress) => (progress.clamp(0.0, 1.0) * 100).round();

/// "Go to Chapter N: Title?", or "Go to Chapter N?" without a title. A title
/// that starts with the chapter label is not repeated after it, and its own
/// closing `.`, `!` or `?` gives way to the question mark.
String constellationsJumpTitle(String chapter, String? title) {
  var rest = title?.trim() ?? '';
  if (rest.toLowerCase().startsWith(chapter.toLowerCase())) {
    final tail = rest.substring(chapter.length);
    if (tail.isEmpty || !RegExp(r'^\w').hasMatch(tail)) {
      rest = tail.replaceFirst(_labelTail, '').trim();
    }
  }
  rest = rest.replaceFirst(_titleEnd, '');
  return rest.isEmpty ? 'Go to $chapter?' : 'Go to $chapter: $rest?';
}

String constellationsJumpFrom(String chapter, double progress) =>
    "You're in $chapter at ${_percent(progress)}%. "
    'A button will bring you back here.';

/// The way back's label: "Chapter M · P%".
String constellationsBackLabel(String chapter, double progress) =>
    '$chapter · ${_percent(progress)}%';

String constellationsBackText(String label) => 'Back to $label';

typedef ConstellationsJumpCopy = ({String title, String quote, String from});

/// The spine section a jump to [at] lands on: a quote's own, or for a
/// section end the start of the next one.
int constellationsJumpTarget(GuideAnchor at) => switch (at) {
  GuideQuote(:final s) => s,
  GuideSectionEnd(:final s) => s + 1,
};

/// The reader's page as a way back, its chapter from titles at or before its
/// own section [s] only.
ConstellationsBack constellationsOrigin(
  StoryGuide guide, {
  required String cfi,
  required int s,
  required double progress,
}) => (
  cfi: cfi,
  chapter: guideSectionChapter(guide, s, long: true),
  progress: progress,
);

Future<ConstellationsBack?> constellationsReaderOrigin(
  ConstellationsSession session, {
  required String cfi,
  required int? spineIndex,
  required double progress,
}) async {
  final guide = session.guide;
  if (guide == null) return null;
  final mapped = spineIndex == null
      ? null
      : await session.guideSectionAt(spineIndex);
  if (!identical(guide, session.guide)) return null;
  return constellationsOrigin(
    guide,
    cfi: cfi,
    s: mapped ?? session.state.value.cut.s,
    progress: progress,
  );
}

String constellationsBackLabelOf(ConstellationsBack back) =>
    constellationsBackLabel(back.chapter, back.progress);

/// The dialog's lines for a jump to [at] from [from]. The title names the
/// chapter the jump lands in: heading and title both come from the nearest
/// titled section at or before the landing section, never a later one.
ConstellationsJumpCopy constellationsJumpCopy(
  StoryGuide guide,
  GuideAnchor at, {
  required ConstellationsBack from,
}) {
  final landing = constellationsJumpTarget(at);
  return (
    title: constellationsJumpTitle(
      guideSectionChapter(guide, landing, long: true),
      guideChapterTitle(guide, landing),
    ),
    quote: at is GuideQuote ? at.q : '',
    from: constellationsJumpFrom(from.chapter, from.progress),
  );
}

/// Asks before a jump. True only for Go. An empty [quote] leaves its line out.
Future<bool> confirmJump(
  BuildContext context, {
  required String title,
  required String quote,
  required String from,
}) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => _JumpDialog(title: title, quote: quote, from: from),
  );
  return go ?? false;
}

class _JumpDialog extends StatelessWidget {
  const _JumpDialog({
    required this.title,
    required this.quote,
    required this.from,
  });

  final String title;
  final String quote;
  final String from;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    void cancel() => Navigator.of(context).pop(false);
    void go() => Navigator.of(context).pop(true);
    return AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (quote.trim().isNotEmpty) ...[
            Container(
              key: const ValueKey('constellations-jump-quote'),
              padding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: colors.primary, width: 3),
                ),
              ),
              child: Text(
                '“${quote.trim()}”',
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium?.copyWith(fontStyle: FontStyle.italic),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            from,
            style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: cancel, child: const Text(_kCancel)),
        FilledButton(onPressed: go, child: const Text(_kGo)),
      ],
    );
  }
}

/// The "Back to Chapter M · P%" chip with a small close control.
class ConstellationsBackChip extends StatelessWidget {
  const ConstellationsBackChip({
    super.key,
    required this.label,
    required this.onBack,
    required this.onClose,
  });

  final String label;
  final VoidCallback onBack;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: colors.inverseSurface,
      elevation: 6,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: InkWell(
              onTap: onBack,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.undo_rounded,
                      size: 18,
                      color: colors.onInverseSurface,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        constellationsBackText(label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelLarge?.copyWith(
                          color: colors.onInverseSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: _kClose,
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            color: colors.onInverseSurface,
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}

/// The chip floating top centre over the reader while [session] holds a way
/// back. Back shows the stored page through [onBack], then releases the
/// freeze; close only releases it. [top] clears the reader's top bar.
class ConstellationsBackLayer extends StatelessWidget {
  const ConstellationsBackLayer({
    super.key,
    required this.session,
    required this.onBack,
    this.top = 0,
  });

  final ConstellationsSession session;
  final void Function(String cfi) onBack;
  final double top;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: session, builder: _build);

  Widget _build(BuildContext context, Widget? _) {
    final back = session.back;
    if (back == null) return const SizedBox.shrink();
    void goBack() {
      onBack(back.cfi);
      session.release();
    }

    return Positioned(
      top: MediaQuery.paddingOf(context).top + top + 8,
      left: 16,
      right: 16,
      child: Center(
        child: ConstellationsBackChip(
          label: constellationsBackLabelOf(back),
          onBack: goBack,
          onClose: session.release,
        ),
      ),
    );
  }
}
