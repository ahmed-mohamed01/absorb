// Fork-owned: the app's corners. One place every rounded surface the fork
// reaches reads its radius from: the theme's shapes (via ForkTheme.dress) and
// the grow-from-cover sheet. See FORK_NOTES.md.
import 'package:flutter/material.dart';

import '../../scoped_prefs.dart';
import '../corner_style.dart';
import 'bo_palette.dart';
import 'theme_store.dart';

class ForkCorners {
  ForkCorners._();

  static const _key = 'fork_corner_style';

  /// Whether the app wears the theme's corners or upstream's (Theme > Corners).
  static final ValueNotifier<ForkCornerStyle> style =
      ValueNotifier(forkCornerStyleDefault);

  /// Reads the signed-in account's choice (ForkSettings.load runs it).
  static Future<void> load() async {
    style.value = forkCornerStyleFromId(await ScopedPrefs.getString(_key));
  }

  static Future<void> set(ForkCornerStyle value) async {
    style.value = value;
    await ScopedPrefs.setString(_key, value.name);
  }

  /// The base radius worn now, under either look, or null for upstream's.
  static double? get base => style.value == ForkCornerStyle.absorb
      ? null
      : BoPalette.radiusFor(ForkTheme.prefs.radius);

  /// The sheet's top corner now, or null for upstream's.
  static double? get sheet {
    final r = base;
    return r == null ? null : forkCornerRadii(r).sheet;
  }

  /// The corner of a sheet growing out of a cover, [t] of the way open, or
  /// null to keep upstream's curve (grow_from_origin.dart's hook).
  static double? grow(double t) => forkGrowCorner(t, sheet: sheet);

  /// Gives [t]'s rounded surfaces the corners of base radius [r]. A widget
  /// that sets its own shape keeps it. [cardSide] is the card's outline.
  static ThemeData shape(ThemeData t, double r, {BorderSide? cardSide}) {
    final radii = forkCornerRadii(r);
    RoundedRectangleBorder rect(double r) =>
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));
    final control = WidgetStatePropertyAll<OutlinedBorder>(rect(radii.control));
    ButtonStyle button(ButtonStyle? s) =>
        (s ?? const ButtonStyle()).copyWith(shape: control);
    final oldCard = t.cardTheme.shape;
    final side = cardSide ??
        (oldCard is RoundedRectangleBorder ? oldCard.side : BorderSide.none);
    return t.copyWith(
      cardTheme: t.cardTheme.copyWith(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radii.card),
          side: side,
        ),
      ),
      navigationBarTheme: t.navigationBarTheme.copyWith(
        indicatorShape: rect(r),
      ),
      searchBarTheme: t.searchBarTheme.copyWith(
        shape: WidgetStatePropertyAll(rect(radii.card)),
      ),
      bottomSheetTheme: t.bottomSheetTheme.copyWith(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radii.sheet)),
        ),
      ),
      dialogTheme: t.dialogTheme.copyWith(shape: rect(radii.dialog)),
      snackBarTheme: t.snackBarTheme.copyWith(shape: rect(radii.card)),
      filledButtonTheme: FilledButtonThemeData(style: button(t.filledButtonTheme.style)),
      elevatedButtonTheme: ElevatedButtonThemeData(style: button(t.elevatedButtonTheme.style)),
      outlinedButtonTheme: OutlinedButtonThemeData(style: button(t.outlinedButtonTheme.style)),
      textButtonTheme: TextButtonThemeData(style: button(t.textButtonTheme.style)),
      segmentedButtonTheme: t.segmentedButtonTheme.copyWith(
        style: button(t.segmentedButtonTheme.style),
      ),
    );
  }

  /// The Absorb look's theme in the chosen corners: Absorb leaves it as is.
  static ThemeData dressAbsorb(ThemeData t) {
    final r = base;
    return r == null ? t : shape(t, r);
  }
}
