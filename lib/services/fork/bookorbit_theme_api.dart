part of '../api_service.dart';

// Fork-owned: reads and writes the account's BookOrbit theme
// (`/user-preferences/theme`) for ForkThemeSync (fork/theme/theme_store.dart).
// A `part` of api_service.dart so it can use the service's request helpers.
// See FORK_NOTES.md.

/// What the server holds: whether the account saves its theme there ("My
/// account" in BookOrbit's Theme settings) and the saved theme, if any.
typedef ForkServerTheme = ({bool accountSync, Map<String, dynamic>? settings});

extension ForkBookOrbitThemeApi on BookOrbitApiService {
  /// Null when the server couldn't be read.
  Future<ForkServerTheme?> forkReadTheme({bool fresh = false}) async {
    try {
      final mine = await _mySettings(fresh: fresh);
      final res = await _boGet('/user-preferences/theme');
      final settings = res is Map ? res['settings'] : null;
      return (
        accountSync: mine['syncThemePreferences'] == true,
        settings: settings is Map ? Map<String, dynamic>.from(settings) : null,
      );
    } catch (e) {
      debugPrint('[BookOrbit] Theme not read: $e');
      return null;
    }
  }

  /// Replaces the saved theme; the server wants every key, as [settings] has.
  Future<bool> forkWriteTheme(Map<String, Object?> settings) async {
    try {
      await _boPut('/user-preferences/theme', {'settings': settings});
      return true;
    } catch (e) {
      debugPrint('[BookOrbit] Theme not saved: $e');
      return false;
    }
  }
}
