// Fork-owned: the reader's story guide link settings (Appearance tab, Story
// guide group). Off by default. See FORK_NOTES.md.
library;

import 'package:flutter/foundation.dart';

import '../scoped_prefs.dart';

class ForkGuideLinkPrefs extends ChangeNotifier {
  ForkGuideLinkPrefs._();

  static final instance = ForkGuideLinkPrefs._();

  static const _kOn = 'ereader_guide_links';
  static const _kMark = 'ereader_guide_links_mark';
  static const _kEvery = 'ereader_guide_links_every';

  /// Names the guide knows show as links on the page.
  bool on = false;

  /// `underline` or `tint`.
  String mark = 'underline';

  /// Every mention, else the first of each name per page.
  bool every = false;

  /// Read again each time a reader opens, so a switched account reads its own.
  Future<void> load() async {
    on = await ScopedPrefs.getBool(_kOn) ?? false;
    mark = await ScopedPrefs.getString(_kMark) == 'tint' ? 'tint' : 'underline';
    every = await ScopedPrefs.getBool(_kEvery) ?? false;
    notifyListeners();
  }

  Future<void> setOn(bool value) async {
    on = value;
    notifyListeners();
    await ScopedPrefs.setBool(_kOn, value);
  }

  Future<void> setMark(String value) async {
    mark = value;
    notifyListeners();
    await ScopedPrefs.setString(_kMark, value);
  }

  Future<void> setEvery(bool value) async {
    every = value;
    notifyListeners();
    await ScopedPrefs.setBool(_kEvery, value);
  }
}
