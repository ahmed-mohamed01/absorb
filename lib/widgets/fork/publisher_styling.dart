import 'package:flutter/material.dart';

import '../../services/scoped_prefs.dart';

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
      'Use your font, spacing, and margins. Applies to this book.',
      style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
    ),
    value: _enabled,
    onChanged: onChanged,
  );
}
