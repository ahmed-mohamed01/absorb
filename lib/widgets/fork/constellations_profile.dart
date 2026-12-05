import 'package:flutter/material.dart';

import '../../services/fork/display_text.dart';
import '../../services/fork/profile_card.dart';
import '../../services/fork/profile_prefs.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import 'constellations_linked_text.dart';

const _showFewer = 'Show fewer';
const _mono = 'monospace';

String _showAll(int n) => 'Show all $n';
String _abilities(int n) => n == 1 ? '1 ability' : '$n abilities';

/// The Traits tab: an entry's card sections, each folding from its header,
/// then its other texts. Facts no longer true at the cut are left out.
class ConstellationsProfile extends StatefulWidget {
  const ConstellationsProfile({
    super.key,
    required this.sections,
    required this.texts,
    required this.chapterOf,
    required this.onOpenEntity,
    this.view,
    this.selfKey,
    this.onPeek,
  });

  final List<ProfileSection> sections;

  /// With a view, names in text sections and plain facts link to their
  /// entries, never [selfKey]'s own.
  final GuideView? view;
  final String? selfKey;
  final List<ProfileText> texts;

  /// The short chapter label for section [s] ("Ch 31").
  final String Function(int s) chapterOf;
  final void Function(String entityKey) onOpenEntity;

  /// Opens the reader where a fact is stated; without it, a fact's info box
  /// only names the chapter.
  final void Function(GuideAnchor at)? onPeek;

  @override
  State<ConstellationsProfile> createState() => _ConstellationsProfileState();
}

class _ConstellationsProfileState extends State<ConstellationsProfile> {
  final _all = <String>{};
  final _open = <String>{};

  void _flip(Set<String> set, String key) => setState(() {
    if (!set.remove(key)) set.add(key);
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: ProfilePrefs.folded,
      builder: (context, folded, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final section in widget.sections)
            _section(context, section, folded.contains(section.id)),
          for (final text in widget.texts)
            _text(context, text, folded.contains(text.id)),
        ],
      ),
    );
  }

  Widget _header(
    BuildContext context,
    String id,
    String label,
    int? count,
    bool folded,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      key: ValueKey('profile-fold-$id'),
      onTap: () => ProfilePrefs.toggleFold(id),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.outlineVariant)),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 6),
              Text(
                '$count',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            const Spacer(),
            Icon(
              folded ? Icons.expand_more : Icons.expand_less,
              size: 20,
              color: colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(BuildContext context, ProfileSection section, bool folded) {
    final status = section.style == ProfileStyle.status;
    final all = _all.contains(section.id);
    final shown = all || section.facts.length <= profileShownFacts
        ? section.facts
        : section.facts.sublist(0, profileShownFacts);
    final rows = [
      for (final fact in shown)
        status
            ? _statusRow(context, section.id, fact)
            : _factRow(context, section, fact),
    ];
    final more = section.facts.length > profileShownFacts
        ? _moreButton(context, section, all)
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(
            context,
            section.id,
            section.label,
            status ? null : section.facts.length,
            folded,
          ),
          if (!folded) ...[
            const SizedBox(height: 6),
            if (status)
              _statusBox(context, section, rows, more)
            else ...[
              ...rows,
              ?more,
            ],
          ],
        ],
      ),
    );
  }

  Widget _moreButton(BuildContext context, ProfileSection section, bool all) =>
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: ValueKey('profile-all-${section.id}'),
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          onPressed: () => _flip(_all, section.id),
          child: Text(all ? _showFewer : _showAll(section.facts.length)),
        ),
      );

  Widget _statusBox(
    BuildContext context,
    ProfileSection section,
    List<Widget> rows,
    Widget? more,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: colors.surfaceContainerHigh,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text(
                _abilities(section.facts.length),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0)
                Divider(height: 1, thickness: 1, color: colors.outlineVariant),
              rows[i],
            ],
            ?more,
          ],
        ),
      ),
    );
  }

  /// Where a fact comes from, kept behind an info icon so it doesn't crowd
  /// the row. Tapped, it names the chapter; with a place to go, picking that
  /// peeks there, as BookOrbit's fact info box does.
  Widget _chapter(BuildContext context, ProfileFact fact) {
    final colors = Theme.of(context).colorScheme;
    final label = 'From ${widget.chapterOf(fact.s)}';
    final icon = SizedBox(
      width: 28,
      height: 24,
      child: Icon(Icons.info_outline, size: 16, color: colors.onSurfaceVariant),
    );
    final at = fact.at;
    final peek = widget.onPeek;
    if (at == null || peek == null) {
      return Tooltip(
        message: label,
        triggerMode: TooltipTriggerMode.tap,
        showDuration: const Duration(seconds: 3),
        child: icon,
      );
    }
    return MenuAnchor(
      style: const MenuStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(6)),
          ),
        ),
      ),
      menuChildren: [
        MenuItemButton(
          leadingIcon: const Icon(Icons.menu_book_outlined, size: 18),
          onPressed: () => peek(at),
          child: Text(label),
        ),
      ],
      builder: (context, menu, _) => Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => menu.isOpen ? menu.close() : menu.open(),
          child: icon,
        ),
      ),
    );
  }

  /// [_chapter] as the last piece of a line of text, so it sits by the words.
  InlineSpan _chapterSpan(BuildContext context, ProfileFact fact) => WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: _chapter(context, fact),
  );

  /// One fact of a list or rows section.
  Widget _factRow(
    BuildContext context,
    ProfileSection section,
    ProfileFact fact,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final body = theme.textTheme.bodyMedium;
    final link = fact.link;
    final name = fact.name;
    final view = widget.view;
    if (link == null && view != null) {
      return _factLine(
        context,
        fact,
        ConstellationsLinkedText(
          text: name == null ? capitaliseFirst(fact.detail) : fact.detail,
          view: view,
          selfKey: widget.selfKey,
          style: body,
          onOpenEntity: widget.onOpenEntity,
          prefix: [
            if (name != null) ...[
              TextSpan(
                text: section.style == ProfileStyle.list
                    ? capitaliseFirst(name)
                    : name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const TextSpan(text: ': '),
            ],
          ],
          suffix: [
            if (fact.stage case final stage?)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: _StageTag(stage),
              ),
            _chapterSpan(context, fact),
          ],
        ),
      );
    }
    final linkStyle = link == null
        ? null
        : (bool pressed) => constellationsLinkStyle(
            colors,
            pressed: pressed,
            color: body?.color,
          ).copyWith(fontWeight: FontWeight.w600);
    return _factLine(
      context,
      fact,
      _PressedLink(
        onTap: link == null ? null : () => widget.onOpenEntity(link),
        builder: (pressed) => Text.rich(
          TextSpan(
            style: body,
            children: [
              if (name != null) ...[
                TextSpan(
                  text: section.style == ProfileStyle.list
                      ? capitaliseFirst(name)
                      : name,
                  style:
                      linkStyle?.call(pressed) ??
                      const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: ': ${fact.detail}'),
              ] else
                TextSpan(
                  text: capitaliseFirst(fact.detail),
                  style: linkStyle?.call(pressed),
                ),
              if (fact.stage case final stage?)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: _StageTag(stage),
                ),
              _chapterSpan(context, fact),
            ],
          ),
        ),
      ),
    );
  }

  /// A fact row's bullet, [text] and chapter.
  Widget _factLine(BuildContext context, ProfileFact fact, Widget text) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8, right: 10),
            child: Container(
              width: 5,
              height: 5,
              color: colors.onSurfaceVariant,
            ),
          ),
          Expanded(child: text),
        ],
      ),
    );
  }

  /// An ability: its name in monospace and its chapter; tap for what it does.
  Widget _statusRow(BuildContext context, String sectionId, ProfileFact fact) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // By the fact itself, so a newer fact on top doesn't open another row.
    final key = '$sectionId:${fact.name}:${fact.detail}:${fact.s}';
    final open = _open.contains(key);
    final name = fact.name;
    final opens = name != null;
    final line = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: name ?? capitaliseFirst(fact.detail),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFamily: name == null ? null : _mono,
                    fontSize: name == null ? null : 13,
                  ),
                ),
                if (fact.stage case final stage?)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: _StageTag(stage),
                  ),
                _chapterSpan(context, fact),
              ],
            ),
          ),
        ),
        if (opens)
          Icon(
            open ? Icons.expand_less : Icons.expand_more,
            size: 18,
            color: colors.onSurfaceVariant,
          ),
      ],
    );
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line,
          if (open && name != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                capitaliseFirst(fact.detail),
                style: theme.textTheme.bodyMedium,
              ),
            ),
        ],
      ),
    );
    if (!opens) return body;
    return InkWell(
      key: ValueKey('profile-fact-$key'),
      onTap: () => _flip(_open, key),
      child: body,
    );
  }

  Widget _text(BuildContext context, ProfileText text, bool folded) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, text.id, text.label, null, folded),
        if (!folded)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: switch (widget.view) {
              final view? => ConstellationsLinkedText(
                text: tidyLine(text.text),
                view: view,
                selfKey: widget.selfKey,
                style: Theme.of(context).textTheme.bodyMedium,
                onOpenEntity: widget.onOpenEntity,
              ),
              null => Text(
                tidyLine(text.text),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            },
          ),
      ],
    ),
  );
}

class _StageTag extends StatelessWidget {
  const _StageTag(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
      ),
    );
  }
}

/// A linked fact: the whole row opens the entry, and its link's underline
/// turns solid while pressed.
class _PressedLink extends StatefulWidget {
  const _PressedLink({required this.onTap, required this.builder});

  final VoidCallback? onTap;
  final Widget Function(bool pressed) builder;

  @override
  State<_PressedLink> createState() => _PressedLinkState();
}

class _PressedLinkState extends State<_PressedLink> {
  bool _pressed = false;

  void _press(bool down) {
    if (_pressed != down) setState(() => _pressed = down);
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    if (onTap == null) return widget.builder(false);
    return GestureDetector(
      onTapDown: (_) => _press(true),
      onTapCancel: () => _press(false),
      onTap: () {
        _press(false);
        onTap();
      },
      child: widget.builder(_pressed),
    );
  }
}
