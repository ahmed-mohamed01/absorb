import 'package:flutter/foundation.dart';

import '../../main.dart' show applyAppearanceFromPrefs;

// Fork-owned: called from AuthProvider._onAccountActivated, which every
// sign-in path runs. See FORK_NOTES.md.

/// Wears the newly signed-in account's look (light or dark mode, colours,
/// shapes). Upstream re-applies it on a switch between saved accounts but not
/// on signing in to a new one, so the app kept the previous account's mode
/// until something re-read it; a settings sync download then flipped it.
Future<void> forkApplyAccountLook() async {
  try {
    await applyAppearanceFromPrefs();
  } catch (e) {
    debugPrint('[Auth] Appearance not applied after sign-in: $e');
  }
}
