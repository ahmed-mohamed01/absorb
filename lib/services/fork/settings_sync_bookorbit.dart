import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../api_service.dart';
import '../settings_sync_service.dart';
import '../user_account_service.dart';

// Fork-owned: settings sync through the signed-in BookOrbit account instead
// of a WebDAV folder. SettingsSyncService keeps all of its own logic (what
// travels, merging, change checks); hooks in it swap only the transport, so
// an Audiobookshelf account still syncs through WebDAV exactly as upstream.
// See FORK_NOTES.md.

const kForkBoSyncTitle = 'Sync settings between devices via BookOrbit';
const kForkBoSyncSubtitle =
    'Keep your settings in step through your BookOrbit account';
const kForkBoSyncDisabled =
    'Settings sync is turned off on your BookOrbit server. An admin can turn it on in BookOrbit under Settings, Fork settings.';
const kForkBoSyncSignedOut = 'Sign in to BookOrbit again to sync';
const kForkBoSyncTooLarge =
    'Your settings are too large for the BookOrbit server to store';
const kForkBoSyncNotReady = 'Not connected to BookOrbit yet';
const kForkBoSyncOffTitle = 'Sync is off on your server';

/// Bumped after a synced download is applied, so screens holding settings in
/// state re-read them. Upstream's Settings screen only re-read its queue mode,
/// and showed the old values until the app restarted.
final forkSettingsImported = ValueNotifier<int>(0);

/// Settings that BookOrbit syncs on its own and so never ride in the settings
/// payload on a BookOrbit account: the light or dark mode travels with the
/// BookOrbit theme (ForkThemeSync).
const kForkBoThemeOwnedSettings = {'themeMode'};

/// The code BookOrbit sends when an admin has settings sync switched off.
const kForkBoSyncDisabledCode = 'ABSORB_SETTINGS_SYNC_DISABLED';

/// Thrown instead of handing back the 403, so the sync service files it as
/// a network failure and backs off rather than asking again every 45 seconds.
class ForkBoSyncDisabledException implements Exception {
  @override
  String toString() => kForkBoSyncDisabled;
}

class ForkBoSettingsSync {
  ForkBoSettingsSync._();

  static BookOrbitApiService? _api;
  static String? _account;

  /// Completes on the first [attach]. At launch the sync service pulls before
  /// sign-in has handed over the API, so the address waits for it once.
  static final Completer<void> _attached = Completer<void>();
  static const _attachWait = Duration(seconds: 20);

  /// The last status BookOrbit answered with, for [describe].
  static int? _lastStatus;
  static bool _serverDisabled = false;

  /// Library's updateAuth hands over the signed-in service (null signed out).
  static void attach(ApiService? api) {
    final bo = api is BookOrbitApiService ? api : null;
    final account = bo == null ? null : UserAccountService().activeScopeKey;
    final firstForAccount = account != null && account != _account;
    _api = bo;
    _account = account;
    if (!_attached.isCompleted) _attached.complete();
    if (firstForAccount) {
      _lastStatus = null;
      _serverDisabled = false;
    }
  }

  /// Whether the signed-in account is on BookOrbit. Read from the saved
  /// account, so it is right at launch before [attach] has run.
  static bool get active {
    final scope = UserAccountService().activeScopeKey;
    if (scope.isEmpty) return false;
    for (final a in UserAccountService().accounts) {
      if (a.scopeKey == scope) return a.backend.isBookOrbit;
    }
    return false;
  }

  static Future<BookOrbitApiService?> _current() async {
    if (!_attached.isCompleted) {
      await _attached.future.timeout(_attachWait, onTimeout: () {});
    }
    final api = _api;
    if (api == null || _account != UserAccountService().activeScopeKey) {
      return null;
    }
    return api;
  }

  /// Stands in for the WebDAV folder address. Null until signed in, which
  /// the sync service reads as "not set up yet".
  static Future<String?> url() async {
    final api = await _current();
    return api == null ? null : '${api.baseUrl}/api/v1/absorb-settings-sync';
  }

  static Future<http.Response> get() async =>
      _note(await (await _require()).forkSettingsSyncGet());

  static Future<http.Response> put(String body) async =>
      _note(await (await _require()).forkSettingsSyncPut(body));

  static Future<BookOrbitApiService> _require() async {
    final api = await _current();
    if (api == null) throw StateError(kForkBoSyncNotReady);
    return api;
  }

  static http.Response _note(http.Response r) {
    _lastStatus = r.statusCode;
    _serverDisabled = isDisabledResponse(r.statusCode, r.body);
    if (_serverDisabled) throw ForkBoSyncDisabledException();
    return r;
  }

  /// Whether BookOrbit refused because the admin switch is off.
  static bool isDisabledResponse(int status, String body) {
    if (status != 403) return false;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        return decoded['code'] == kForkBoSyncDisabledCode ||
            decoded['errorCode'] == kForkBoSyncDisabledCode;
      }
    } catch (_) {}
    return false;
  }

  /// Whether settings entry [key] stays off the payload, both ways.
  static bool staysLocal(String key) => staysLocalFor(key, active: active);

  static bool staysLocalFor(String key, {required bool active}) =>
      active && kForkBoThemeOwnedSettings.contains(key);

  /// The status banner's heading when the last problem was the admin switch;
  /// upstream's says the server could not be reached, which it was.
  static String? problemTitle() =>
      active && _serverDisabled ? kForkBoSyncOffTitle : null;

  /// The sync page's wording for [r] when BookOrbit carries the sync, or
  /// null to keep upstream's. Upstream's speaks of WebDAV addresses and
  /// passwords, which a BookOrbit user never typed.
  static String? describe(SyncResult r) {
    if (!active) return null;
    return describeFor(
      r.status,
      lastStatus: _lastStatus,
      serverDisabled: _serverDisabled,
    );
  }

  static String? describeFor(
    SyncStatus status, {
    int? lastStatus,
    bool serverDisabled = false,
  }) {
    if (status == SyncStatus.ok || status == SyncStatus.noRemote) return null;
    if (serverDisabled) return kForkBoSyncDisabled;
    if (status == SyncStatus.notConfigured) return kForkBoSyncNotReady;
    if (status == SyncStatus.authFailed) return kForkBoSyncSignedOut;
    if (lastStatus == 413) return kForkBoSyncTooLarge;
    return null;
  }

  /// The line under "Last synced": which server holds the settings.
  static String summary() {
    final base = _api?.baseUrl;
    final host = base == null ? null : Uri.tryParse(base)?.host;
    return (host == null || host.isEmpty) ? 'BookOrbit' : 'BookOrbit  ·  $host';
  }
}

/// The fork does not use ReadMeABook, so its sync switch stays hidden.
const kForkShowRmabSync = false;
