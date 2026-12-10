import 'dart:convert';

const _unknownDevice = 'Unknown device';
const _unknownPlatform = 'Unknown platform';
const _thisDevice = '(this device)';
const _bookOrbit = 'BookOrbit';
const _copyRestored = 'Settings copy restored';
const _copyUnchanged = 'Nothing changed';
const _copyFailed = 'Could not restore this settings copy';

enum ForkSettingsPlatform {
  android('Android'),
  ios('iOS'),
  windows('Windows'),
  macos('macOS'),
  linux('Linux');

  const ForkSettingsPlatform(this.label);

  final String label;

  static ForkSettingsPlatform? parse(String? name) {
    for (final platform in values) {
      if (platform.name == name) return platform;
    }
    return null;
  }
}

class ForkSettingsDevice {
  const ForkSettingsDevice(this.platform, this.name);

  factory ForkSettingsDevice.named(
    ForkSettingsPlatform platform, {
    String? name,
    String? manufacturer,
  }) {
    final model = _text(name);
    final maker = _text(manufacturer);
    if (platform != ForkSettingsPlatform.android || maker == null) {
      return ForkSettingsDevice(platform, model ?? platform.label);
    }
    if (model == null) return ForkSettingsDevice(platform, maker);
    final lowerModel = model.toLowerCase();
    final lowerMaker = maker.toLowerCase();
    final deviceName =
        lowerModel == lowerMaker || lowerModel.startsWith('$lowerMaker ')
        ? model
        : '$maker $model';
    return ForkSettingsDevice(platform, deviceName);
  }

  final ForkSettingsPlatform platform;
  final String name;

  Map<String, String> toJson() => {'name': name, 'platform': platform.name};

  static String? nameFromPayload(String body) {
    final payload = jsonDecode(body);
    final device = payload is Map ? payload['device'] : null;
    return device is Map ? _text(device['name']) : null;
  }
}

class ForkSettingsVersion {
  const ForkSettingsVersion({
    required this.id,
    required this.createdAt,
    required this.bytes,
    this.deviceName,
    this.devicePlatform,
    this.appVersion,
  });

  final int id;
  final DateTime createdAt;
  final int bytes;
  final String? deviceName;
  final String? devicePlatform;
  final String? appVersion;

  String get label {
    final platform = ForkSettingsPlatform.parse(devicePlatform);
    return '${deviceName ?? _unknownDevice} · '
        '${platform?.label ?? devicePlatform ?? _unknownPlatform}';
  }

  /// Keeps the server's newest-first order. A valid empty list is distinct
  /// from an unreadable response, which the picker shows as an error.
  static List<ForkSettingsVersion> parseList(String body) {
    final decoded = jsonDecode(body);
    final rows = decoded is Map ? decoded['versions'] : null;
    if (rows is! List) throw const FormatException('Missing versions list');
    return rows.map(_parse).toList(growable: false);
  }

  static ForkSettingsVersion _parse(Object? row) {
    if (row is! Map) throw const FormatException('Invalid version');
    final id = row['id'];
    final bytes = row['bytes'];
    final createdAt = _text(row['createdAt']);
    final date = createdAt == null ? null : DateTime.tryParse(createdAt);
    if (id is! int || bytes is! int || bytes < 0 || date == null) {
      throw const FormatException('Invalid version metadata');
    }
    return ForkSettingsVersion(
      id: id,
      createdAt: date,
      bytes: bytes,
      deviceName: _text(row['deviceName']),
      devicePlatform: _text(row['devicePlatform']),
      appVersion: _text(row['appVersion']),
    );
  }
}

String forkSettingsSyncSummary({
  String? host,
  String? lastDevice,
  String? thisDevice,
}) {
  if (lastDevice == null) {
    return (host == null || host.isEmpty)
        ? _bookOrbit
        : '$_bookOrbit  ·  $host';
  }
  final suffix = lastDevice == thisDevice ? ' $_thisDevice' : '';
  return 'From $lastDevice$suffix · $_bookOrbit';
}

enum ForkSettingsRestoreOutcome { applied, unchanged, failed }

class ForkSettingsRestoreResult {
  const ForkSettingsRestoreResult(this.outcome, {this.problem});

  final ForkSettingsRestoreOutcome outcome;
  final String? problem;

  String describe() =>
      problem ??
      switch (outcome) {
        ForkSettingsRestoreOutcome.applied => _copyRestored,
        ForkSettingsRestoreOutcome.unchanged => _copyUnchanged,
        ForkSettingsRestoreOutcome.failed => _copyFailed,
      };
}

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;
