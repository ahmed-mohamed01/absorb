// Fork-owned: text to speech for EPUBs with no narration. Which engine reads
// (the phone's own voices or BookOrbit's), the voice and speed, and whether
// the mark follows each word or each sentence. A book can keep its own voice
// and speed. See FORK_NOTES.md.

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../scoped_prefs.dart';

/// BookOrbit answered that it will never read a sentence (a bad request, not
/// a blip): asking again would not help. Here, beside [ForkTtsVoice], so the
/// API part of `api_service.dart` can throw it.
class ForkTtsRefused implements Exception {
  const ForkTtsRefused();
}

/// Which voices read the book: the phone's own, or BookOrbit's server.
enum ForkTtsEngineKind { device, server }

/// A voice, as either engine names it. [id] is what the engine is given back;
/// [label] is what the lists show.
@immutable
class ForkTtsVoice {
  const ForkTtsVoice({
    required this.id,
    required this.label,
    this.locale = '',
    this.detail = '',
    this.providerId,
  });

  final String id;
  final String label;
  final String locale;

  /// Gender or quality, when the engine says.
  final String detail;

  /// BookOrbit's provider for a server voice.
  final String? providerId;

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'locale': locale,
    'detail': detail,
    if (providerId != null) 'providerId': providerId,
  };

  static ForkTtsVoice? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    return ForkTtsVoice(
      id: id,
      label: '${raw['label'] ?? id}',
      locale: '${raw['locale'] ?? ''}',
      detail: '${raw['detail'] ?? ''}',
      providerId: raw['providerId'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ForkTtsVoice && other.id == id && other.providerId == providerId;

  @override
  int get hashCode => Object.hash(id, providerId);
}

/// The voice and speed one book reads with.
@immutable
class ForkTtsChoice {
  const ForkTtsChoice({required this.engine, this.voice, this.speed = 1.0});
  final ForkTtsEngineKind engine;
  final ForkTtsVoice? voice;
  final double speed;

  ForkTtsChoice copyWith({ForkTtsVoice? voice, double? speed}) => ForkTtsChoice(
    engine: engine,
    voice: voice ?? this.voice,
    speed: speed ?? this.speed,
  );
}

/// The voice the voice sheet shows and saves, and whether for this book:
/// BookOrbit's ([standingInFor], [serverForBook]) while the phone's voice
/// only stands in for it, so a change there isn't saved over it.
(ForkTtsChoice, bool) forkTtsSheetChoice({
  required ForkTtsChoice current,
  required bool forBook,
  ForkTtsChoice? standingInFor,
  bool serverForBook = false,
}) =>
    standingInFor != null ? (standingInFor, serverForBook) : (current, forBook);

/// What a choice made in the voice sheet does once it closes, judged by
/// what is true then, not when it opened (the phone may have stepped in
/// meanwhile). [toServer]: the phone stands in, so the choice is the
/// BookOrbit voice to go back to, and only its speed reaches the phone.
/// [restart]: the sentence is read again because what is heard changed.
({bool toServer, bool restart}) forkTtsSheetOutcome({
  required bool fellBack,
  required ForkTtsChoice opened,
  required ForkTtsChoice picked,
}) {
  final speed = picked.speed != opened.speed;
  if (fellBack) return (toServer: true, restart: speed);
  return (
    toServer: false,
    restart: speed || picked.voice?.id != opened.voice?.id,
  );
}

class ForkTtsSettings {
  ForkTtsSettings._();

  static const _enabledKey = 'fork_tts_enabled';
  static const _engineKey = 'fork_tts_engine';
  static const _speedKey = 'fork_tts_speed';
  static String _voiceKey(ForkTtsEngineKind e) => 'fork_tts_voice_${e.name}';
  static String _bookKey(String itemId) => 'fork_tts_book_$itemId';

  static const minSpeed = 0.5;
  static const maxSpeed = 3.0;

  static Future<bool> enabled() async =>
      await ScopedPrefs.getBool(_enabledKey) ?? true;

  static Future<void> setEnabled(bool on) =>
      ScopedPrefs.setBool(_enabledKey, on);

  /// The engine in use. Server needs a BookOrbit account, so without one
  /// it is always the phone's.
  static Future<ForkTtsEngineKind> engine({required bool bookOrbit}) async {
    if (!bookOrbit) return ForkTtsEngineKind.device;
    final saved = await ScopedPrefs.getString(_engineKey);
    return saved == ForkTtsEngineKind.device.name
        ? ForkTtsEngineKind.device
        : ForkTtsEngineKind.server;
  }

  static Future<void> setEngine(ForkTtsEngineKind e) =>
      ScopedPrefs.setString(_engineKey, e.name);

  static Future<double> defaultSpeed() async =>
      clampSpeed(await ScopedPrefs.getDouble(_speedKey) ?? 1.0);

  /// Whether a default speed was ever set here.
  static Future<bool> hasDefaultSpeed() async =>
      await ScopedPrefs.getDouble(_speedKey) != null;

  static Future<void> setDefaultSpeed(double s) =>
      ScopedPrefs.setDouble(_speedKey, clampSpeed(s));

  static Future<ForkTtsVoice?> defaultVoice(ForkTtsEngineKind e) async {
    final raw = await ScopedPrefs.getString(_voiceKey(e));
    if (raw == null) return null;
    try {
      return ForkTtsVoice.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  static Future<void> setDefaultVoice(ForkTtsEngineKind e, ForkTtsVoice v) =>
      ScopedPrefs.setString(_voiceKey(e), jsonEncode(v.toJson()));

  static String _recentKey(ForkTtsEngineKind e) => 'fork_tts_recent_${e.name}';

  /// The voices last picked for [e], newest first, as their ids.
  static Future<List<String>> recentVoices(ForkTtsEngineKind e) async =>
      await ScopedPrefs.getStringList(_recentKey(e));

  /// Puts [id] first among [e]'s recent voices, keeping the last eight.
  static Future<void> noteVoice(ForkTtsEngineKind e, String id) async {
    final ids = forkTtsRecent(await recentVoices(e), id);
    await ScopedPrefs.setStringList(_recentKey(e), ids);
  }

  static double clampSpeed(double s) =>
      double.parse(s.clamp(minSpeed, maxSpeed).toStringAsFixed(2));

  /// What [itemId] reads with: its own voice and speed when it has them
  /// (for the engine in use), otherwise the defaults.
  static Future<ForkTtsChoice> forBook(
    String itemId, {
    required bool bookOrbit,
  }) async {
    final e = await engine(bookOrbit: bookOrbit);
    var voice = await defaultVoice(e);
    var speed = await defaultSpeed();
    final raw = await ScopedPrefs.getString(_bookKey(itemId));
    if (raw != null) {
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        if (m['engine'] == e.name) {
          voice = ForkTtsVoice.fromJson(m['voice']) ?? voice;
          final s = m['speed'];
          if (s is num) speed = clampSpeed(s.toDouble());
        }
      } catch (_) {}
    }
    return ForkTtsChoice(engine: e, voice: voice, speed: speed);
  }

  /// Keeps [choice] for this book only.
  static Future<void> setForBook(String itemId, ForkTtsChoice choice) =>
      ScopedPrefs.setString(
        _bookKey(itemId),
        jsonEncode({
          'engine': choice.engine.name,
          'voice': choice.voice?.toJson(),
          'speed': choice.speed,
        }),
      );

  static Future<bool> hasBookChoice(String itemId) async =>
      await ScopedPrefs.getString(_bookKey(itemId)) != null;

  /// Makes [choice] the default for every book, and drops this book's own.
  static Future<void> setForAll(String itemId, ForkTtsChoice choice) async {
    if (choice.voice != null)
      await setDefaultVoice(choice.engine, choice.voice!);
    await setDefaultSpeed(choice.speed);
    await ScopedPrefs.remove(_bookKey(itemId));
  }
}

/// [recent] with [id] moved to the front, eight at most.
List<String> forkTtsRecent(List<String> recent, String id) =>
    [id, ...recent.where((r) => r != id)].take(8).toList();

/// The voices the sheet opens with: [active] first, then up to [others]
/// more, the recently used ones before the rest. [all] is in list order.
List<ForkTtsVoice> forkTtsShortList(
  List<ForkTtsVoice> all,
  ForkTtsVoice? active,
  List<String> recent, {
  int others = 4,
}) {
  final out = <ForkTtsVoice>[];
  final at = active == null ? null : all.where((v) => v == active).firstOrNull;
  if (at != null) out.add(at);
  final limit = out.length + others;
  for (final id in recent) {
    if (out.length >= limit) break;
    final v = all.where((v) => v.id == id && !out.contains(v)).firstOrNull;
    if (v != null) out.add(v);
  }
  for (final v in all) {
    if (out.length >= limit) break;
    if (!out.contains(v)) out.add(v);
  }
  return out;
}
