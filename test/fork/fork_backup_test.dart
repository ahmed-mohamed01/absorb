import 'package:absorb/services/fork/fork_backup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'export picks allowlisted keys with their types and skips caches',
    () async {
      SharedPreferences.setMockInitialValues({
        'fork_haptics_level': 'strong',
        'fork_haptics_taps': false,
        'fork_guide_folded_sections': ['a', 'b'],
        'fork_tts_speed': 1.5,
        'forkUnattendedMinutes': 30,
        'fork_corner_style': 'sharp',
        'fork_library_snapshot_root': '{"big":1}',
        'fork_stats_weeks': '{}',
        'fork_bt_offsets': '{"x":1}',
        'token': 'secret',
      });
      final out = await forkBackupExport();
      final g = out['global'] as Map;
      final s = out['scoped'] as Map;
      expect(g['fork_haptics_level'], 'strong');
      expect(g['fork_haptics_taps'], false);
      expect(g['fork_guide_folded_sections'], ['a', 'b']);
      expect(s['fork_tts_speed'], 1.5);
      expect(s['forkUnattendedMinutes'], 30);
      expect(s['fork_corner_style'], 'sharp');
      final all = {...g, ...s};
      expect(all.containsKey('fork_library_snapshot_root'), isFalse);
      expect(all.containsKey('fork_stats_weeks'), isFalse);
      expect(all.containsKey('fork_bt_offsets'), isFalse);
      expect(all.containsKey('token'), isFalse);
    },
  );

  test('import restores values and round trips', () async {
    SharedPreferences.setMockInitialValues({
      'fork_haptics_level': 'strong',
      'fork_tts_speed': 2.0,
      'fork_guide_folded_sections': ['a'],
    });
    final backup = await forkBackupExport();
    SharedPreferences.setMockInitialValues({});
    await forkBackupImport({'fork': backup}, reload: false);
    final p = await SharedPreferences.getInstance();
    expect(p.getString('fork_haptics_level'), 'strong');
    expect(p.getDouble('fork_tts_speed'), 2.0);
    expect(p.getStringList('fork_guide_folded_sections'), ['a']);
  });

  test('unknown keys and wrong types are ignored', () async {
    SharedPreferences.setMockInitialValues({'fork_haptics_taps': true});
    await forkBackupImport({
      'fork': {
        'global': {
          'fork_haptics_taps': 'yes',
          'fork_haptics_level': 5,
          'fork_guide_folded_sections': ['a', 1],
          'fork_library_snapshot_root': 'x',
          'token': 'x',
        },
        'scoped': 'nope',
      },
    }, reload: false);
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('fork_haptics_taps'), true);
    expect(p.getKeys(), {'fork_haptics_taps'});
  });

  test('a backup without a fork section changes nothing', () async {
    SharedPreferences.setMockInitialValues({'fork_haptics_taps': false});
    await forkBackupImport({'version': 3, 'settings': {}}, reload: false);
    await forkBackupImport({'fork': 'bad'}, reload: false);
    final p = await SharedPreferences.getInstance();
    expect(p.getKeys(), {'fork_haptics_taps'});
    expect(p.getBool('fork_haptics_taps'), false);
  });
}
