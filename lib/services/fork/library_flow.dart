// Fork-owned: the untethered Library and Absorbing flow for BookOrbit.
// The hooks are listed in FORK_NOTES.md.

import '../api_service.dart';

// The provider reaches the library snapshot through this import.
export 'library_snapshot.dart';
export 'offline_library_cache.dart'
    show ForkOfflineLibraryCache, ForkOfflineCacheHost;
export 'offline_continue.dart';
export 'offline_percents.dart';
export 'saved_widgets.dart';
export 'snapshot_scope.dart';
export 'hidden_settings.dart';

/// The untethered library flow: what the Library tab, Home and the player
/// share now that one selected library no longer drives all three.
class ForkLibraryFlow {
  /// True while the signed-in server is BookOrbit; the Absorbing page then
  /// shows every library and a library switch never stops playback, as if
  /// the "Unified Absorbing page" setting were on.
  static bool unifiedAbsorbing = false;

  /// The Book Dock and the Watchlist: BookOrbit tools listed as libraries, visited rather than kept.
  static bool isVirtualLibrary(String? id) =>
      id == ApiService.bookDockLibraryId || id == ApiService.watchlistLibraryId;

  /// The Book Dock and the Watchlist are visited, not kept, so the Library
  /// tab reopens on the last real library.
  static String? restoreLibraryId({
    required String? saved,
    required String? lastBook,
  }) => isVirtualLibrary(saved) ? lastBook : saved;

  /// Whether the library's last `updateAuth` ran signed in, from the key it
  /// kept: null after a logout or before the first sign-in, and prefixed
  /// `signed-out:` (the library provider's key) while a lapsed session shows
  /// what is on the phone. Read from the key rather than the AuthProvider,
  /// which is the same live object and already says signed in by the time
  /// it notifies about a fresh sign-in.
  static bool wasSignedIn(String? lastAuthKey) =>
      lastAuthKey != null && !lastAuthKey.startsWith('signed-out:');
}
