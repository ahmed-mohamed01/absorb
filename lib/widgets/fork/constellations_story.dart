import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import 'constellations_list.dart';

const _kYouAreHere = 'You are here';
const _kShowsOnceFinished = "This chapter's summary shows once you finish it.";

const _kScrollUp = '\u2191 Scroll up for older chapters';
const _kYouAreOn = 'You are on';

/// The pinned label: "You are on Chapter 15" for a numbered chapter, else
/// "You are on" and its title.
String _youAreOn(String? label) {
  if (label == null) return _kYouAreHere;
  final number = RegExp(r'^\s*(\d+)\b').firstMatch(label)?[1];
  final chip = constellationsChipSection(label);
  if (number != null) return '$_kYouAreOn Chapter $number';
  if (chip.startsWith('Ch ')) return '$_kYouAreOn Chapter ${chip.substring(3)}';
  return '$_kYouAreOn $label';
}

// The timeline's geometry: the line runs down the dots' middle.
// From the top of You are here to the middle of its dot.
const _kHereDot = _kHereTop + 3 + 6;
const _kSide = 16.0;
const _kRail = 20.0;
const _kGap = 12.0;
const _kHereTop = 10.0;
const _kHereBottom = 12.0;

/// The Story tab: the summaries up to the cut, oldest at the top, read by
/// scrolling up. The line stays still while the chapters pass it. It opens
/// with You are here mid-screen and the newest summary above it; scrolling
/// up carries You are here down until it rests on the bottom edge, and the
/// older chapters pass beneath it.
class ConstellationsStory extends StatefulWidget {
  const ConstellationsStory({
    super.key,
    required this.guide,
    required this.view,
    required this.cut,
  });

  final StoryGuide guide;
  final GuideView view;
  final ReaderCut cut;

  @override
  State<ConstellationsStory> createState() => _ConstellationsStoryState();
}

class _ConstellationsStoryState extends State<ConstellationsStory> {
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

  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final summaries = widget.view.summaries;
    final section = constellationsSectionLabel(widget.guide, widget.cut.s);
    final here = _Here(
      label: [_kYouAreHere, ?section].join(' · '),
      pinnedLabel: _youAreOn(section),
      note: _currentHidden ? _kShowsOnceFinished : null,
      hint: summaries.isEmpty ? null : _kScrollUp,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final extent = here.extent(context, box.maxWidth);
        // At rest You are here sits mid-screen; this room below it scrolls
        // away first, then the pinned header holds the bottom edge.
        final below = math.max(0.0, box.maxHeight / 2 - extent);
        return Stack(
          children: [
            // The still line, ending at You are here's dot: mid-screen on
            // open, at the bottom edge once pinned.
            Positioned.fill(
              child: ListenableBuilder(
                listenable: _scroll,
                builder: (_, _) {
                  final scrolled = _scroll.hasClients ? _scroll.offset : 0.0;
                  return Padding(
                    padding: EdgeInsets.only(
                      left: _kSide + _kRail / 2 - 1,
                      bottom:
                          math.max(0.0, below - scrolled) + extent - _kHereDot,
                    ),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Container(width: 2, color: cs.outlineVariant),
                    ),
                  );
                },
              ),
            ),
            CustomScrollView(
              controller: _scroll,
              primary: false,
              reverse: true,
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: below)),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _HereHeader(here, extent, _scroll, below),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(_kSide, 0, _kSide, 24),
                  sliver: SliverList.builder(
                    itemCount: summaries.length,
                    // Index 0 is the newest, drawn just above You are here.
                    itemBuilder: (_, index) {
                      final summary = summaries[summaries.length - 1 - index];
                      return _TimelineEntry(
                        label: constellationsSectionLabel(
                          widget.guide,
                          summary.through.s,
                        ),
                        text: summary.text,
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// You are here: the reader's place, what shows once the chapter is done,
/// and the hint to scroll up.
class _Here extends StatelessWidget {
  const _Here({
    required this.label,
    required this.pinnedLabel,
    required this.note,
    required this.hint,
    this.pinned = false,
  });

  final String label;

  /// Shown once it rests on the bottom edge.
  final String pinnedLabel;
  final bool pinned;
  final String? note;
  final String? hint;

  TextStyle? _labelStyle(BuildContext context) => Theme.of(
    context,
  ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700);

  TextStyle? _smallStyle(BuildContext context) =>
      Theme.of(context).textTheme.bodySmall;

  /// Its height at [width], so the pinned header is exactly as tall.
  double extent(BuildContext context, double width) {
    final textWidth = math.max(1.0, width - 2 * _kSide - _kRail - _kGap);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double height(String text, TextStyle? style, int? maxLines) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: maxLines,
      )..layout(maxWidth: textWidth);
      final h = painter.height;
      painter.dispose();
      return h;
    }

    var total = _kHereTop + _kHereBottom;
    total += math.max(
      height(label, _labelStyle(context), 1),
      height(pinnedLabel, _labelStyle(context), 1),
    );
    if (note case final note?)
      total += 4 + height(note, _smallStyle(context), null);
    if (hint case final hint?)
      total += 4 + height(hint, _smallStyle(context), 1);
    // A pixel spare, so rounding never overflows it.
    return total.ceilToDouble() + 1;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final small = _smallStyle(context)?.copyWith(color: cs.onSurfaceVariant);
    return ColoredBox(
      color: cs.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          _kSide,
          _kHereTop,
          _kSide,
          _kHereBottom,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: _kRail,
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: cs.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: _kGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pinned ? pinnedLabel : label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _labelStyle(context)?.copyWith(color: cs.primary),
                  ),
                  if (note case final note?) ...[
                    const SizedBox(height: 4),
                    Text(note, style: small),
                  ],
                  if (hint case final hint?) ...[
                    const SizedBox(height: 4),
                    Text(
                      hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HereHeader extends SliverPersistentHeaderDelegate {
  _HereHeader(this.here, this.extent, this.scroll, this.below);

  final _Here here;
  final double extent;
  final ScrollController scroll;

  /// How far the list scrolls before You are here reaches the bottom edge.
  final double below;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      ListenableBuilder(
        listenable: scroll,
        builder: (_, _) {
          final pinned = scroll.hasClients && scroll.offset >= below + 1;
          return pinned
              ? _Here(
                  label: here.label,
                  pinnedLabel: here.pinnedLabel,
                  note: here.note,
                  hint: here.hint,
                  pinned: true,
                )
              : here;
        },
      );

  @override
  bool shouldRebuild(_HereHeader old) =>
      old.extent != extent ||
      old.below != below ||
      old.scroll != scroll ||
      old.here.label != here.label ||
      old.here.pinnedLabel != here.pinnedLabel ||
      old.here.note != here.note ||
      old.here.hint != here.hint;
}

/// One summary: its dot on the still line, its chapter and its text.
class _TimelineEntry extends StatelessWidget {
  const _TimelineEntry({required this.label, required this.text});

  final String? label;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _kRail,
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: cs.outline,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: _kGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (label != null)
                  Text(
                    label!,
                    style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                if (label != null) const SizedBox(height: 4),
                Text(text, style: tt.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
