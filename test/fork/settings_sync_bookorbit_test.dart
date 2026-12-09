import 'dart:convert';

import 'package:absorb/services/fork/settings_sync_bookorbit.dart';
import 'package:absorb/services/settings_sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isDisabledResponse', () {
    String body(Map<String, Object?> m) => jsonEncode(m);

    test('a 403 carrying the switch-off code', () {
      expect(
        ForkBoSettingsSync.isDisabledResponse(
          403,
          body({'code': kForkBoSyncDisabledCode}),
        ),
        isTrue,
      );
      expect(
        ForkBoSettingsSync.isDisabledResponse(
          403,
          body({'errorCode': kForkBoSyncDisabledCode}),
        ),
        isTrue,
      );
    });

    test('any other refusal is not the switch', () {
      expect(
        ForkBoSettingsSync.isDisabledResponse(
          403,
          body({'code': 'API_KEY_READ_ONLY'}),
        ),
        isFalse,
      );
      expect(ForkBoSettingsSync.isDisabledResponse(403, 'Forbidden'), isFalse);
      expect(
        ForkBoSettingsSync.isDisabledResponse(
          401,
          body({'code': kForkBoSyncDisabledCode}),
        ),
        isFalse,
      );
      expect(ForkBoSettingsSync.isDisabledResponse(200, ''), isFalse);
    });
  });

  group('describeFor', () {
    test('success keeps upstream wording', () {
      expect(ForkBoSettingsSync.describeFor(SyncStatus.ok), isNull);
      expect(ForkBoSettingsSync.describeFor(SyncStatus.noRemote), isNull);
    });

    test('switch off wins over the status it was filed under', () {
      expect(
        ForkBoSettingsSync.describeFor(
          SyncStatus.network,
          serverDisabled: true,
        ),
        kForkBoSyncDisabled,
      );
    });

    test('no WebDAV wording for BookOrbit failures', () {
      expect(
        ForkBoSettingsSync.describeFor(SyncStatus.notConfigured),
        kForkBoSyncNotReady,
      );
      expect(
        ForkBoSettingsSync.describeFor(SyncStatus.authFailed),
        kForkBoSyncSignedOut,
      );
      expect(
        ForkBoSettingsSync.describeFor(SyncStatus.network, lastStatus: 413),
        kForkBoSyncTooLarge,
      );
      expect(
        ForkBoSettingsSync.describeFor(SyncStatus.network, lastStatus: 500),
        isNull,
      );
    });
  });

  group('staysLocalFor', () {
    test('the mode stays off the payload on BookOrbit', () {
      expect(
        ForkBoSettingsSync.staysLocalFor('themeMode', active: true),
        isTrue,
      );
    });
    test('WebDAV keeps carrying it, and other settings travel', () {
      expect(
        ForkBoSettingsSync.staysLocalFor('themeMode', active: false),
        isFalse,
      );
      expect(
        ForkBoSettingsSync.staysLocalFor('defaultSpeed', active: true),
        isFalse,
      );
    });
  });

  test('a WebDAV account keeps upstream banner heading', () {
    expect(ForkBoSettingsSync.problemTitle(), isNull);
  });

  test('signed out of everything, WebDAV stays in charge', () {
    expect(ForkBoSettingsSync.active, isFalse);
    expect(
      ForkBoSettingsSync.describe(const SyncResult(SyncStatus.authFailed)),
      isNull,
    );
  });
}
