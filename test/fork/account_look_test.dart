import 'package:absorb/main.dart' show applyThemeMode, themeNotifier;
import 'package:absorb/providers/fork/account_look.dart';
import 'package:absorb/services/player_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a new account with no saved mode wears the default, not the last account\'s', () async {
    // The previous account left the app light.
    applyThemeMode('light');
    expect(themeNotifier.value, ThemeMode.light);

    await forkApplyAccountLook();

    expect(themeNotifier.value, ThemeMode.dark);
  });

  test('a new account wears its own saved mode', () async {
    applyThemeMode('dark');
    await PlayerSettings.setThemeMode('light');

    await forkApplyAccountLook();

    expect(themeNotifier.value, ThemeMode.light);
  });
}
