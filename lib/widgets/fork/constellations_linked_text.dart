import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/story_guide_cut.dart';

/// How a name that opens another entry looks wherever the guide shows one,
/// as BookOrbit's `ENTRY_LINK_CLASS`: the text's own colour over a faint
/// dotted underline that turns solid while pressed.
TextStyle constellationsLinkStyle(
  ColorScheme colors, {
  bool pressed = false,
  Color? color,
}) => TextStyle(
  decoration: TextDecoration.underline,
  decorationStyle: pressed
      ? TextDecorationStyle.solid
      : TextDecorationStyle.dotted,
  decorationColor: pressed
      ? (color ?? colors.onSurface)
      : colors.onSurfaceVariant.withValues(alpha: 0.6),
);

/// [text], one paragraph, with the names `linkNames` finds at the cut as
/// links to their pages: each entry once, never the page's own entity
/// ([selfKey]) or one [linked] earlier in the same paragraph.
class ConstellationsLinkedText extends StatefulWidget {
  const ConstellationsLinkedText({
    super.key,
    required this.text,
    required this.view,
    required this.onOpenEntity,
    this.selfKey,
    this.linked = const [],
    this.style,
    this.maxLines,
    this.overflow,
    this.prefix = const [],
    this.suffix = const [],
  });

  final String text;
  final GuideView view;
  final String? selfKey;
  final List<String> linked;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  /// Spans around the linked text, such as a fact's name and stage tag.
  final List<InlineSpan> prefix;
  final List<InlineSpan> suffix;
  final void Function(String entityKey) onOpenEntity;

  @override
  State<ConstellationsLinkedText> createState() =>
      _ConstellationsLinkedTextState();
}

class _ConstellationsLinkedTextState extends State<ConstellationsLinkedText> {
  List<TextSpanPart> _parts = const [];
  final List<TapGestureRecognizer> _taps = [];
  int? _pressed;

  @override
  void initState() {
    super.initState();
    _split();
  }

  @override
  void didUpdateWidget(ConstellationsLinkedText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text ||
        old.view != widget.view ||
        old.selfKey != widget.selfKey ||
        !listEquals(old.linked, widget.linked)) {
      _split();
    }
  }

  void _split() {
    _disposeTaps();
    _pressed = null;
    _parts = linkNames(
      widget.text,
      widget.view,
      self: widget.selfKey,
      linked: widget.linked,
    );
    for (final part in _parts) {
      final key = part.key;
      if (key == null) continue;
      final index = _taps.length;
      void press(bool down) {
        if (!mounted) return;
        setState(() => _pressed = down ? index : null);
      }

      _taps.add(
        TapGestureRecognizer()
          ..onTapDown = ((_) => press(true))
          ..onTapCancel = (() => press(false))
          ..onTap = () {
            press(false);
            widget.onOpenEntity(key);
          },
      );
    }
  }

  void _disposeTaps() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _disposeTaps();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    var tap = 0;
    return Text.rich(
      TextSpan(
        children: [
          ...widget.prefix,
          for (final part in _parts)
            if (part.key == null)
              TextSpan(text: part.text)
            else
              TextSpan(
                text: part.text,
                style: constellationsLinkStyle(
                  colors,
                  pressed: _pressed == tap,
                  color: widget.style?.color,
                ),
                recognizer: _taps[tap++],
              ),
          ...widget.suffix,
        ],
      ),
      style: widget.style,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
  }
}
