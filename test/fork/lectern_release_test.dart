import 'package:absorb/services/update_policy.dart';
import 'package:flutter_test/flutter_test.dart';

// The release workflow (.github/workflows/lectern-release.yml) tags releases
// v<version>-<upstream build x 100 + n> and names APKs lectern-<...>.apk.
// These pin that the app's update check reads both the way it should.
void main() {
  test('a Lectern release is newer than the build it replaces', () {
    // Installed today: upstream's numbering, or an earlier Lectern release.
    expect(
      compareUpdateVersions('v1.15.1-31201', '1.15.1+312'),
      greaterThan(0),
    );
    expect(
      compareUpdateVersions('v1.15.1-31202', '1.15.1+31201'),
      greaterThan(0),
    );
    // After an upstream sync the counter restarts above the old builds.
    expect(
      compareUpdateVersions('v1.15.2-31301', '1.15.1+31299'),
      greaterThan(0),
    );
    expect(compareUpdateVersions('v1.15.1-31201', '1.15.1+31201'), 0);
  });

  test('the update check picks the renamed Lectern APKs', () {
    const names = [
      'lectern-1.15.1-31201-all-universal.apk',
      'lectern-1.15.1-31201-arm64-v8a.apk',
      'lectern-1.15.1-31201-armeabi-v7a.apk',
      'lectern-1.15.1-31201-x86_64.apk',
    ];
    final assets = [
      for (final n in names) UpdateReleaseAsset(name: n, downloadUrl: 'u/$n'),
    ];
    expect(
      selectAndroidUpdateAsset(
        assets: assets,
        supportedAbis: ['arm64-v8a'],
      )?.name,
      'lectern-1.15.1-31201-arm64-v8a.apk',
    );
    expect(
      selectAndroidUpdateAsset(
        assets: assets,
        supportedAbis: ['riscv64'],
      )?.name,
      'lectern-1.15.1-31201-all-universal.apk',
    );
    expect(androidUpdatePackageLabel(assets[1]), 'arm64-v8a APK • build 31201');
  });
}
