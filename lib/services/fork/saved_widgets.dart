import 'dart:async';

import 'package:flutter/foundation.dart';

import 'dashboard_widgets_model.dart';
import 'home_prefs.dart';
import 'library_snapshot.dart';

// Fork-owned: the Dashboard widget strip's last good payload, kept on disk
// beside the library snapshot (same account folder and pruning), so a cold
// start shows the strip in the same frame as the saved shelves instead of
// pushing them down when its fetch lands. BookOrbit phones only (the
// snapshot's `forkSnapshotOn`). See FORK_NOTES.md.

/// The saved widget payload of the account being loaded.
class ForkSavedWidgets {
  ForkSavedWidgets._();

  static const _kind = 'widgets';
  static const _id = 'dashboard';

  /// The payload and the account it belongs to; the strip listens.
  static final notifier =
      ValueNotifier<({String scope, ForkDashboardWidgets data})?>(null);

  /// Bumped by every read and save, so an older read never lands over them.
  static int _seq = 0;

  /// The saved payload for [scope], or null when there is none in memory.
  static ForkDashboardWidgets? forScope(String scope) {
    final v = notifier.value;
    return v != null && v.scope == scope ? v.data : null;
  }

  /// Reads [scope]'s saved payload at an account load, with the account's
  /// hide-widgets choice, so a strip shown from it never appears and then
  /// vanishes. Drops the previous account's at once.
  static Future<void> readEarly(String scope) async {
    final seq = ++_seq;
    notifier.value = null;
    final SnapshotData? snap;
    try {
      (snap, _) = await (
        ForkLibrarySnapshot.read(scope, _kind, _id, inline: true),
        ForkHomePrefs.load(),
      ).wait;
    } catch (e) {
      debugPrint('[Snapshot] saved widgets unreadable: $e');
      return;
    }
    if (seq != _seq || ForkLibrarySnapshot.currentScope != scope) return;
    final data = snap == null || snap.data.isEmpty
        ? null
        : forkWidgetsFromJson(snap.data.first);
    if (data != null) notifier.value = (scope: scope, data: data);
  }

  /// Keeps [data], just fetched for [scope], in memory and on disk.
  /// A cached answer served again is not written again.
  static void save(String scope, ForkDashboardWidgets data) {
    final v = notifier.value;
    if (v != null && v.scope == scope && identical(v.data, data)) return;
    _seq++;
    notifier.value = (scope: scope, data: data);
    unawaited(
      ForkLibrarySnapshot.write(scope, _kind, _id, [forkWidgetsToJson(data)]),
    );
  }
}
