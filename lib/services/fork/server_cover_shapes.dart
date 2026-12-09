// Fork-owned: keeps BookOrbit's per-library cover shapes
// (`PlayerSettings.serverRectByLibrary`) across launches, so an offline start
// still draws each library in its shape. See FORK_NOTES.md.

import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;

import '../player_settings.dart';
import '../scoped_prefs.dart';
import 'offline_cover_frames.dart';

class ForkServerCoverShapes {
  static const _key = 'fork_serverCoverShapes';
  static bool _restored = false;

  /// Fills the shapes from the last saved copy while nothing has loaded
  /// them from the server yet. Reads the store once per launch.
  static Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    if (PlayerSettings.serverRectByLibrary.isNotEmpty) return;
    final saved = forkDecodeServerShapes(await ScopedPrefs.getString(_key));
    if (PlayerSettings.serverRectByLibrary.isEmpty) {
      PlayerSettings.serverRectByLibrary = saved;
    }
  }

  /// Takes the shapes read from the server's library list and saves them.
  /// Without a library list ([loaded] false, as offline) the restored shapes
  /// stay. Returns whether they changed.
  static bool take(Map<String, bool> shapes, {required bool loaded}) {
    if (!loaded) return false;
    _restored = true;
    if (mapEquals(shapes, PlayerSettings.serverRectByLibrary)) return false;
    PlayerSettings.serverRectByLibrary = shapes;
    unawaited(ScopedPrefs.setString(_key, forkEncodeServerShapes(shapes)));
    return true;
  }
}
