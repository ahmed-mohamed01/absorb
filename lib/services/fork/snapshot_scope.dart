import 'dart:convert';

import 'package:crypto/crypto.dart';

// Fork-owned, pure Dart: which account the library snapshot may be saved
// for, and which saved folders belong to no account any more. See
// FORK_NOTES.md.

/// The account an account load is for. A switch or sign-in moves the
/// active scope a few awaits before `updateAuth` starts the new load (and
/// bumps the load generation), so a Home fetch of the old account can land
/// in between, with the new scope current. Saving is allowed only for the
/// scope recorded with the current generation.
class ForkScopeGuard {
  String? _scope;
  int? _generation;

  /// Records [scope] as the account of load [generation].
  void record(String scope, int generation) {
    _scope = scope;
    _generation = generation;
  }

  /// Whether a save under [scope] during load [generation] is for the
  /// account that load is for. A load the guard hasn't seen (one that did
  /// not start fresh) takes the scope current when it first saves.
  bool allows(String scope, int generation) {
    if (_generation != generation) record(scope, generation);
    return scope == _scope;
  }
}

/// The snapshot folder name of an account scope.
String forkSnapshotFolder(String scope) =>
    sha1.convert(utf8.encode(scope.isEmpty ? '-' : scope)).toString();

/// The folders in [folders] that belong to none of [scopes]. Nothing when
/// no account is known, so a half-loaded account list never wipes them.
List<String> forkOrphanFolders(
  Iterable<String> folders,
  Iterable<String> scopes,
) {
  final known = {for (final s in scopes) forkSnapshotFolder(s)};
  if (known.isEmpty) return const [];
  return [
    for (final f in folders)
      if (!known.contains(f)) f,
  ];
}

/// Whether an empty Home is really empty: every library behind it answered
/// the one-item request ([answers], null for a failed one) with a total of
/// 0. An empty Home is otherwise a failed fetch (`getPersonalizedView`
/// answers null for any failure, which reads as no shelves).
bool forkHomeIsEmpty(List<Map<String, dynamic>?> answers) =>
    answers.isNotEmpty &&
    answers.every((a) => a != null && a['total'] is num && a['total'] == 0);

/// Whether the saved account list ([raw], `UserAccountService`'s JSON) is
/// really empty: an unsaved list (null) or one that doesn't read is not, so
/// a read failure never wipes every account's saved library.
bool forkNoAccountsSaved(String? raw) {
  if (raw == null) return false;
  try {
    final list = jsonDecode(raw);
    return list is List && list.isEmpty;
  } catch (_) {
    return false;
  }
}
