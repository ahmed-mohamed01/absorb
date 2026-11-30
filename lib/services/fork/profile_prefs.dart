import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which entry tab was open last and which profile sections are folded, kept
/// across entries and launches. Section ids are the card's (`skills`,
/// `looks`), so folding Abilities folds it on every entry.
class ProfilePrefs {
  ProfilePrefs._();

  static const _foldedKey = 'fork_guide_folded_sections';
  static const _tabKey = 'fork_guide_entry_tab';

  static final folded = ValueNotifier<Set<String>>(const {});
  static final tab = ValueNotifier<String?>(null);
  static Future<void>? _loading;

  /// Reads the saved state once; later calls return the same future.
  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      folded.value = {...folded.value, ...?prefs.getStringList(_foldedKey)};
      tab.value ??= prefs.getString(_tabKey);
    } catch (e) {
      debugPrint('[ProfilePrefs] load failed: $e');
    }
  }

  /// Forgets what was loaded, so a test starts from the mock store.
  @visibleForTesting
  static void reset() {
    _loading = null;
    folded.value = const {};
    tab.value = null;
  }

  static void toggleFold(String id) {
    final next = {...folded.value};
    if (!next.remove(id)) next.add(id);
    folded.value = next;
    _save((p) => p.setStringList(_foldedKey, next.toList()..sort()));
  }

  static void setTab(String id) {
    tab.value = id;
    _save((p) => p.setString(_tabKey, id));
  }

  static void _save(Future<bool> Function(SharedPreferences) write) {
    SharedPreferences.getInstance().then(write).catchError((Object e) {
      debugPrint('[ProfilePrefs] save failed: $e');
      return false;
    });
  }
}
