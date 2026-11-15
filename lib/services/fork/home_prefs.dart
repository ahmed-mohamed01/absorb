// Fork-owned: Home settings that live only in this app, per account: whether
// the Dashboard's widget strip shows, and how its shelves' cards look (cover
// size, titles, authors). See FORK_NOTES.md.
import 'package:flutter/foundation.dart';

import '../scoped_prefs.dart';
import '../user_account_service.dart';

/// The cover sizes Customize home offers, with their scale against the
/// Library grid's tile.
const forkHomeCoverSizes = {'small': 0.8, 'medium': 1.0, 'large': 1.3};

/// How the Dashboard's shelf cards look.
typedef ForkHomeLook = ({String coverSize, bool titles, bool authors});

/// Home settings kept on this device.
class ForkHomePrefs {
  ForkHomePrefs._();

  static const _hideWidgetsKey = 'fork_home_hide_widgets';
  static const _coverSizeKey = 'fork_home_cover_size';
  static const _titlesKey = 'fork_home_show_titles';
  static const _authorsKey = 'fork_home_show_authors';

  /// Whether Home hides the Dashboard's widget strip.
  static final hideWidgets = ValueNotifier<bool>(false);

  /// How the shelf cards look; Customize home changes it live and saves it
  /// on Done.
  static final look = ValueNotifier<ForkHomeLook>((coverSize: 'medium', titles: true, authors: true));

  /// The shelf covers' scale against the Library grid's tile.
  static double get coverScale => forkHomeCoverSizes[look.value.coverSize] ?? 1.0;

  /// The account Customize home is editing, whose unsaved look [look]
  /// holds; [load] leaves it alone while that account is signed in. Another
  /// account (a switch or sign-out mid-edit) gets its own look at once.
  static String? holdLookFor;

  static bool get _holding => holdLookFor != null && holdLookFor == UserAccountService().activeScopeKey;

  /// Reads the saved values for the signed-in account into the notifiers.
  static Future<void> load() async {
    hideWidgets.value = await ScopedPrefs.getBool(_hideWidgetsKey) ?? false;
    final size = await ScopedPrefs.getString(_coverSizeKey);
    final titles = await ScopedPrefs.getBool(_titlesKey) ?? true;
    final authors = await ScopedPrefs.getBool(_authorsKey) ?? true;
    if (_holding) return;
    look.value = (
      coverSize: forkHomeCoverSizes.containsKey(size) ? size! : 'medium',
      titles: titles,
      authors: authors,
    );
  }

  /// Saves whether the widget strip is hidden.
  static Future<void> setHideWidgets(bool hide) async {
    hideWidgets.value = hide;
    await ScopedPrefs.setBool(_hideWidgetsKey, hide);
  }

  /// Saves how the shelf cards look.
  static Future<void> setLook(ForkHomeLook value) async {
    look.value = value;
    await ScopedPrefs.setString(_coverSizeKey, value.coverSize);
    await ScopedPrefs.setBool(_titlesKey, value.titles);
    await ScopedPrefs.setBool(_authorsKey, value.authors);
  }
}
