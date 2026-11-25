// Fork-owned: sets the Bluetooth sync offset from the earbuds in use and
// remembers it per pair (FORK_NOTES.md). Hooked into LyricsService's route
// check, so the transcript and the reader's read along both follow it, and
// the sync buttons show and nudge the same value.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../player_settings.dart';
import 'bt_offset_pick.dart';

class ForkBtRouteOffset {
  ForkBtRouteOffset._();

  static const _channel = MethodChannel('com.absorb.fork_audio_route');
  static const _savedKey = 'fork_bt_offsets';
  static const _autoKey = 'fork_bt_auto_offset';

  /// Only Android reports which earbuds play and their delay.
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool? _auto;

  /// The switch was just turned on: keep the offset in use for these
  /// earbuds rather than their saved one.
  static bool _adopt = false;

  /// The pair the offset was last set for; null when not on Bluetooth or
  /// not set yet.
  static String? _device;

  /// Runs the reads and writes of the per-pair offsets one at a time, so a
  /// sync nudge during a route check is neither lost nor written over.
  static Future<void> _queue = Future.value();

  static Future<T> _inTurn<T>(Future<T> Function() run) {
    final done = _queue.then((_) => run());
    _queue = done.then((_) {}, onError: (_) {});
    return done;
  }

  /// Whether the offset follows the connected earbuds.
  static Future<bool> isAuto() async {
    return _auto ??=
        (await SharedPreferences.getInstance()).getBool(_autoKey) ?? true;
  }

  /// [isAuto] without waiting, for a switch. Loaded with the fork's
  /// settings at start, so it is known by the time any sheet opens.
  static bool get autoNow => _auto ?? true;

  /// Turns the switch to [value]. [_auto] changes before the first await,
  /// so a caller can redraw at once.
  static Future<void> setAuto(bool value) async {
    _auto = value;
    _adopt = value;
    _device = null;
    await (await SharedPreferences.getInstance()).setBool(_autoKey, value);
  }

  static Future<({String key, int latencyMs})?> _output() async {
    if (!supported) return null;
    try {
      final r = await _channel.invokeMapMethod<String, Object?>(
        'bluetoothOutput',
      );
      if (r == null) return null;
      final key = forkBtDeviceKey(
        r['name'] as String?,
        r['address'] as String?,
      );
      if (key == null) return null;
      return (key: key, latencyMs: (r['latencyMs'] as int?) ?? -1);
    } catch (_) {
      return null;
    }
  }

  static Map<String, int> _saved(SharedPreferences prefs) {
    try {
      final raw = jsonDecode(prefs.getString(_savedKey) ?? '{}') as Map;
      return {
        for (final e in raw.entries)
          if (e.value is int) e.key as String: e.value as int,
      };
    } catch (_) {
      return {};
    }
  }

  /// True when the route check should run again although Bluetooth was
  /// already on: other earbuds took over, or the offset isn't set for them.
  static Future<bool> changed(bool bluetooth) async {
    if (!await isAuto() || !bluetooth) return false;
    final out = await _output();
    return out != null && out.key != _device;
  }

  /// The offset to use, given the stored one [current] for this output.
  static Future<int> offsetFor(bool bluetooth, int current) async {
    if (!await isAuto() || !bluetooth) {
      _device = null;
      return current;
    }
    final out = await _output();
    if (out == null) {
      _device = null;
      return current;
    }
    return _inTurn(() async {
      final prefs = await SharedPreferences.getInstance();
      final saved = _saved(prefs);
      final pick = forkPickBtOffset(
        device: out.key,
        saved: saved,
        current: current,
        reportedMs: out.latencyMs,
        adopt: _adopt,
      );
      _adopt = false;
      _device = out.key;
      if (pick.isNew) {
        saved[out.key] = pick.ms;
        await prefs.setString(_savedKey, jsonEncode(saved));
        debugPrint(
          '[Lyrics] earbuds offset set to ${pick.ms}ms '
          '(reported delay ${out.latencyMs}ms)',
        );
      }
      if (pick.ms != current) {
        await PlayerSettings.setTranscriptOffsetMs(pick.ms, bluetooth: true);
      }
      return pick.ms;
    });
  }

  /// Keeps a hand-tuned offset for the earbuds it was tuned on.
  static Future<void> remember(bool bluetooth, int ms) async {
    if (!bluetooth || !await isAuto()) return;
    await _inTurn(() async {
      final device = _device;
      if (device == null) return;
      final prefs = await SharedPreferences.getInstance();
      final saved = _saved(prefs);
      saved[device] = ms;
      await prefs.setString(_savedKey, jsonEncode(saved));
    });
  }
}
