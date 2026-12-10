import 'dart:io';

import 'package:absorb/services/fork/rmab_hidden.dart';
import 'package:absorb/services/settings_sync_service.dart';
import 'package:absorb/widgets/nav_hold_options.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Files that reach ReadMeABook today, each one gated by `forkShowRmab`.
/// A new upstream file on this list is a new entry point: gate it, document
/// it in FORK_NOTES.md (Hidden upstream UI), then add it here.
const _gatedFiles = {
  'lib/screens/admin_rmab_screen.dart',
  'lib/screens/admin_screen.dart',
  'lib/screens/app_shell.dart',
  'lib/screens/library_screen.dart',
  'lib/screens/settings_screen.dart',
  'lib/screens/upcoming_releases_screen.dart',
  'lib/services/rmab_service.dart',
  'lib/widgets/audible_series_sheet.dart',
  'lib/widgets/rmab_book_detail_sheet.dart',
  'lib/widgets/rmab_config_sheet.dart',
  'lib/widgets/rmab_search_results_sheet.dart',
};

final _rmabEntry = RegExp(
  r'showRmab\w*\(|AdminRmabScreen\(|RmabService\(|kRmab\w*Key|RmabLocalRequestCache',
);

void main() {
  test('ReadMeABook stays hidden', () {
    expect(forkShowRmab, isFalse);
  });

  test('a ReadMeABook sync switched on before the hide no longer syncs',
      () async {
    // Its token would travel with the settings, and the switch that turns
    // it off is hidden.
    SharedPreferences.setMockInitialValues({});
    await SettingsSyncService().setSyncRmab(true);
    expect(await SettingsSyncService().getSyncRmab(), isFalse);
  });

  test('no ReadMeABook nav hold action is offered, even when set up', () {
    const admin = NavHoldAdmin(pages: navHoldAdminPages, scans: true);
    for (final o in navHoldOptions.where((o) => o.id.startsWith('rmab'))) {
      expect(
        navHoldIdAvailable(o.id,
            admin: admin, rmabConfigured: true, rmabWeb: true),
        isFalse,
        reason: o.id,
      );
    }
    final all = navHoldAllIds(admin: admin, libraryIds: const ['lib1']);
    final menu = navHoldDefaultMenu(
        admin: admin, rmabConfigured: true, rmabWeb: true);
    expect(all.where((id) => id.startsWith('rmab')), isEmpty);
    expect(menu.where((id) => id.startsWith('rmab')), isEmpty);
  });

  test('no new ReadMeABook entry point outside the gated files', () {
    final hits = <String>{
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            !f.path.startsWith('lib/l10n/') &&
            _rmabEntry.hasMatch(f.readAsStringSync()))
          f.path,
    };
    expect(hits, _gatedFiles);
  });
}
