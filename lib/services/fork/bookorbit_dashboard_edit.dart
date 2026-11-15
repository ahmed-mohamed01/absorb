part of '../api_service.dart';

// Fork-owned: reads and saves the Dashboard layout Home's Customize page
// edits (dashboard_layout_model.dart). The hook is its `part` line in
// api_service.dart. See FORK_NOTES.md.

/// Reads and saves the BookOrbit Dashboard's shelves and widgets.
extension ForkDashboardEditApi on BookOrbitApiService {
  /// The layout as the server has it now, with the user's book Smart
  /// Scopes for the Add sheet, or null when the read fails.
  Future<({ForkDashboardLayout layout, List<({int id, String name})> scopes})?> forkReadDashboardLayout({
    required bool hideWidgets,
  }) async {
    try {
      final (me, scopes) = await (_boGet('/auth/me'), _bookScopes().catchError((_) => <Map<String, dynamic>>[])).wait;
      final settings = (me as Map<String, dynamic>)['settings'];
      return (
        layout: ForkDashboardLayout.fromSettings(
          settings is Map ? Map<String, dynamic>.from(settings) : const {},
          hideWidgets: hideWidgets,
        ),
        scopes: [
          for (final s in scopes)
            if (s['id'] is num && (s['id'] as num) >= 1)
              (id: (s['id'] as num).toInt(), name: '${s['name'] ?? 'Smart Scope'}'),
        ],
      );
    } catch (e) {
      debugPrint('[BookOrbit] Dashboard layout read failed: $e');
      return null;
    }
  }

  /// Saves [layout]'s [shelves] and [widgets] over freshly read settings,
  /// then drops the cached settings, widgets and shelves so Home loads the
  /// new layout.
  Future<bool> forkSaveDashboardLayout(ForkDashboardLayout layout, {bool shelves = true, bool widgets = true}) async {
    final gen = _forkCacheGeneration;
    try {
      final me = await _boGet('/auth/me') as Map<String, dynamic>;
      final raw = me['settings'];
      final settings = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      final patch = layout.settingsPatch(settings, shelves: shelves, widgets: widgets);
      await _boPatch('/users/me/settings', {'settings': patch});
      // The caches were cleared meanwhile (an account switch): they are
      // another account's now.
      if (gen != _forkCacheGeneration) return true;
      // A failed read straight after falls back to these, not the old ones.
      _forkLastSettings[_cleanBaseUrl] = {...settings, ...patch};
      BookOrbitApiService._recent.remove(_key(_forkDashboardConfigKey));
      BookOrbitApiService._recent.remove(_key(_forkWidgetsKey));
      BookOrbitApiService._recent.remove(_key('auth-me'));
      BookOrbitApiService._recent.removeWhere((key, _) => key.startsWith('personalized:'));
      return true;
    } catch (e) {
      debugPrint('[BookOrbit] Dashboard layout save failed: $e');
      return false;
    }
  }
}
