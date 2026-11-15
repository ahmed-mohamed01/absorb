// Fork-owned: Home settings that live only in this app, per account. Today
// that is whether the Dashboard's widget strip shows. See FORK_NOTES.md.
import 'package:flutter/foundation.dart';

import '../scoped_prefs.dart';

/// Home settings kept on this device.
class ForkHomePrefs {
  ForkHomePrefs._();

  static const _hideWidgetsKey = 'fork_home_hide_widgets';

  /// Whether Home hides the Dashboard's widget strip.
  static final hideWidgets = ValueNotifier<bool>(false);

  /// Reads the saved values for the signed-in account into the notifiers.
  static Future<void> load() async {
    hideWidgets.value = await ScopedPrefs.getBool(_hideWidgetsKey) ?? false;
  }

  /// Saves whether the widget strip is hidden.
  static Future<void> setHideWidgets(bool hide) async {
    hideWidgets.value = hide;
    await ScopedPrefs.setBool(_hideWidgetsKey, hide);
  }
}
