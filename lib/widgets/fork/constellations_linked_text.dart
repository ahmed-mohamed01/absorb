import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/story_guide_cut.dart';

/// [text] with the names `linkNames` finds at the cut as links to their
/// pages. A name of the page's own entity ([selfKey]) stays plain.
class ConstellationsLinkedText extends StatefulWidget {
  const ConstellationsLinkedText({
    super.key,
    required this.text,
    required this.view,
    required this.onOpenEntity,
    this.selfKey,
    this.style,
  });

  final String text;
  final GuideView view;
  final String? selfKey;
  final TextStyle? style;
  final void Function(String entityKey) onOpenEntity;

  @override
  State<ConstellationsLinkedText> createState() =>
      _ConstellationsLinkedTextState();
}

class _ConstellationsLinkedTextState extends State<ConstellationsLinkedText> {
  List<TextSpanPart> _parts = const [];
  final List<TapGestureRecognizer> _taps = [];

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
        old.selfKey != widget.selfKey) {
      _split();
    }
  }

  void _split() {
    _disposeTaps();
    _parts = linkNames(widget.text, widget.view);
    for (final part in _parts) {
      final key = part.key;
      if (key == null || key == widget.selfKey) continue;
      _taps.add(TapGestureRecognizer()..onTap = () => widget.onOpenEntity(key));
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
    final link = TextStyle(
      color: colors.primary,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
      decorationColor: colors.primary.withValues(alpha: 0.5),
    );
    var tap = 0;
    return Text.rich(
      TextSpan(
        children: [
          for (final part in _parts)
            if (part.key == null || part.key == widget.selfKey)
              TextSpan(text: part.text)
            else
              TextSpan(text: part.text, style: link, recognizer: _taps[tap++]),
        ],
      ),
      style: widget.style,
    );
  }
}
