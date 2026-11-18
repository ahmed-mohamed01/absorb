import 'package:flutter/material.dart';

import '../../services/scoped_prefs.dart';
import 'ebook_reader_cfi.dart';

class PublisherStyling {
  PublisherStyling(String itemId)
    : _key = 'ereader_override_publisher_styling_$itemId';

  final String _key;
  bool _enabled = false;
  bool _changing = false;
  String? _anchor;

  String? get anchor => _anchor;

  Future<void> load() async {
    _enabled = await ScopedPrefs.getBool(_key) ?? false;
  }

  Future<void> change(bool enabled, Future<bool> Function() reload) async {
    if (_changing || enabled == _enabled) return;
    _changing = true;
    final previous = _enabled;
    _enabled = enabled;
    try {
      if (await reload()) {
        await ScopedPrefs.setBool(_key, enabled);
      } else {
        _enabled = previous;
      }
    } finally {
      _changing = false;
    }
  }

  String? anchorForReload(String? current, {required bool waitingForProgress}) {
    if (waitingForProgress) return null;
    // The new page can start before the passage we reopened. Keep the passage
    // as the target across repeated toggles until the reader navigates.
    return _anchor ??= current;
  }

  void clearAnchor() => _anchor = null;

  /// The reader landed on the page from [start] to [end]. A page without the
  /// kept passage on it came from a move, not a style relayout (a search,
  /// sync or auto advance jump, say), so the passage no longer stands for the
  /// reader's place.
  void relocated(String start, String end) {
    final anchor = _anchor;
    if (anchor != null && !cfiOnPage(anchor, start, end)) _anchor = null;
  }

  Map<String, Object?>? values({
    required String? fontFamily,
    required double lineHeight,
    required double paragraphSpacing,
    required int verticalMargin,
    Map<String, String> typography = const {},
  }) => _enabled
      ? {
          'fontFamily': fontFamily,
          'lineHeight': lineHeight,
          'paragraphSpacing': paragraphSpacing < 0 ? null : paragraphSpacing,
          'verticalMargin': verticalMargin,
          if (typography.isNotEmpty) 'typography': typography,
        }
      : null;

  Widget switchTile(
    TextTheme text,
    ColorScheme colors,
    ValueChanged<bool> onChanged,
  ) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text('Override publisher styling', style: text.bodyMedium),
    subtitle: Text(
      'Use your font, spacing, and margins.',
      style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
    ),
    value: _enabled,
    onChanged: onChanged,
  );
}
