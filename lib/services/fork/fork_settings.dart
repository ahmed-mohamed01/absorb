// Fork-owned: settings only this fork has, changed on the Fork settings page
// (widgets/fork/fork_settings_screen.dart). Cached for grid builders and
// loaded beside PlayerSettings' cached values. See FORK_NOTES.md.
import 'dart:async';

import 'unattended_policy.dart';
import '../player_settings.dart';
import '../scoped_prefs.dart';
import 'bt_route_offset.dart';
import 'haptics.dart';
import 'home_prefs.dart';
import 'sheet_opening.dart';
import 'theme/theme_store.dart';

class ForkSettings {
  ForkSettings._();

  static const _ownCoverShapesKey = 'forkOwnCoverShapes';
  static const _singleBookSeriesKey = 'forkSingleBookSeriesAsBooks';
  static const _stillListeningKey = 'forkStillListeningCheck';
  static const _unattendedEndGuardKey = 'forkUnattendedEndGuard';
  static const _unattendedMinutesKey = 'forkUnattendedMinutes';

  /// Whether the Library grid, the Dashboard's shelves and their sheets and
  /// the author and narrator sheets draw each BookOrbit book in its own cover
  /// shape (portrait ebooks, square audiobooks) rather than all in the
  /// library's cover shape. The series sheet always does.
  static bool ownCoverShapes = true;

  /// Whether, with Collapse series on, a series holding one book shows as
  /// that book in the Library grid and the author sheet's series grouping
  /// (single_book_series.dart) rather than as a series tile.
  static bool singleBookSeriesAsBooks = true;

  /// Whether, after [unattendedMinutes] with no touch or player control, a
  /// chime and a fade ask "Still listening?" (unattended_listening.dart).
  static bool stillListeningCheck = true;

  /// Whether, with nobody there for [unattendedMinutes], playback stops before
  /// a book's end instead of finishing it unheard.
  static bool unattendedEndGuard = true;

  /// How long without a touch or a player control counts as away.
  static int unattendedMinutes = forkUnattendedDefaultMinutes;

  /// How stackable sheets open (sheet_opening.dart).
  static ForkSheetOpening sheetOpening = ForkSheetOpening.slide;

  /// Reads the cached values for the signed-in server.
  static Future<void> load() async {
    // Read now, without holding up the rest, so the Match Bluetooth delay
    // switch shows its saved state.
    unawaited(ForkBtRouteOffset.isAuto());
    ownCoverShapes = await ScopedPrefs.getBool(_ownCoverShapesKey) ?? true;
    singleBookSeriesAsBooks =
        await ScopedPrefs.getBool(_singleBookSeriesKey) ?? true;
    stillListeningCheck = await ScopedPrefs.getBool(_stillListeningKey) ?? true;
    unattendedEndGuard =
        await ScopedPrefs.getBool(_unattendedEndGuardKey) ?? true;
    final saved =
        await ScopedPrefs.getInt(_unattendedMinutesKey) ??
        forkUnattendedDefaultMinutes;
    unattendedMinutes = forkUnattendedMinuteChoices.reduce(
      (a, b) => (saved - a).abs() <= (saved - b).abs() ? a : b,
    );
    sheetOpening = parseForkSheetOpening(
      await ScopedPrefs.getString(forkSheetOpenKey),
    );
    await ForkTheme.load();
    await ForkCorners.load();
    await ForkHomePrefs.load();
    await ForkHaptics.load();
  }

  static Future<void> setStillListeningCheck(bool value) async {
    stillListeningCheck = value;
    await ScopedPrefs.setBool(_stillListeningKey, value);
  }

  static Future<void> setUnattendedEndGuard(bool value) async {
    unattendedEndGuard = value;
    await ScopedPrefs.setBool(_unattendedEndGuardKey, value);
  }

  static Future<void> setUnattendedMinutes(int value) async {
    unattendedMinutes = value;
    await ScopedPrefs.setInt(_unattendedMinutesKey, value);
  }

  static Future<void> setSheetOpening(ForkSheetOpening value) async {
    sheetOpening = value;
    await ScopedPrefs.setString(forkSheetOpenKey, value.name);
  }

  static Future<void> setOwnCoverShapes(bool value) async {
    ownCoverShapes = value;
    await ScopedPrefs.setBool(_ownCoverShapesKey, value);
    PlayerSettings.notifySettingsChanged();
  }

  static Future<void> setSingleBookSeriesAsBooks(bool value) async {
    singleBookSeriesAsBooks = value;
    await ScopedPrefs.setBool(_singleBookSeriesKey, value);
    PlayerSettings.notifySettingsChanged();
  }
}
