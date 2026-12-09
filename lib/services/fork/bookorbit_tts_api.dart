part of '../api_service.dart';

// Fork-owned: BookOrbit's text to speech (its Kokoro voices), for reading an
// EPUB aloud when it has no narration. See FORK_NOTES.md and
// lib/services/fork/tts_engines.dart.

final _forkTtsVoicesCache = Expando<(DateTime, Future<List<ForkTtsVoice>>)>();

extension ForkBookOrbitTtsApi on BookOrbitApiService {
  /// The account's saved voice and speed on the server, or null.
  Future<Map<String, dynamic>?> forkTtsPreferences() async {
    try {
      final r = await _boGet('/tts/preferences');
      return r is Map ? Map<String, dynamic>.from(r) : null;
    } catch (e) {
      debugPrint('[TTS] server preferences not read: $e');
      return null;
    }
  }

  /// Every voice of every provider the server offers, providers in its
  /// order. Kept for ten minutes, so the voice sheet and each start don't
  /// ask again; a failed answer is not kept.
  Future<List<ForkTtsVoice>> forkTtsVoices() {
    final had = _forkTtsVoicesCache[this];
    if (had != null && DateTime.now().difference(had.$1) < const Duration(minutes: 10)) {
      return had.$2;
    }
    final f = _forkTtsReadVoices();
    _forkTtsVoicesCache[this] = (DateTime.now(), f);
    f.then((v) {
      if (v.isEmpty) _forkTtsVoicesCache[this] = null;
    }, onError: (_) => _forkTtsVoicesCache[this] = null);
    return f;
  }

  Future<List<ForkTtsVoice>> _forkTtsReadVoices() async {
    final providers = await _boGet('/tts/providers');
    final ids = [
      for (final p in (providers is List ? providers : const []).whereType<Map>())
        if ('${p['id'] ?? ''}'.isNotEmpty) '${p['id']}',
    ];
    final lists = await Future.wait(ids.map((pid) async {
      try {
        final vs = await _boGet('/tts/voices', {'providerId': pid});
        return [
          for (final v in (vs is List ? vs : const []).whereType<Map>())
            if ('${v['id'] ?? ''}'.isNotEmpty)
              ForkTtsVoice(
                id: '${v['id']}',
                label: '${v['name'] ?? v['shortName'] ?? v['id']}',
                locale: '${v['locale'] ?? v['language'] ?? ''}',
                detail: '${v['gender'] ?? ''}',
                providerId: pid,
              ),
        ];
      } catch (e) {
        debugPrint('[TTS] voices of provider $pid not read: $e');
        return const <ForkTtsVoice>[];
      }
    }));
    return [for (final l in lists) ...l];
  }

  /// [text] read by [voice] at [speed], as audio bytes (mp3 unless the
  /// server says otherwise). Null when the server would not.
  Future<Uint8List?> forkTtsSynthesize(
    String text, {
    required String providerId,
    String? voiceId,
    double speed = 1.0,
  }) async {
    final r = await _authPost(
      _boUri('/tts/synthesize'),
      body: jsonEncode({
        'text': text,
        'providerId': providerId,
        if (voiceId != null) 'voiceId': voiceId,
        'speed': speed,
        'format': 'mp3',
      }),
      timeout: const Duration(seconds: 60),
    );
    // Text the server will never read; a sign-in or busy answer is a blip.
    if (r.statusCode == 400 || r.statusCode == 413 || r.statusCode == 422) {
      debugPrint('[TTS] synthesize refused for good: ${r.statusCode}');
      throw const ForkTtsRefused();
    }
    if (r.statusCode < 200 || r.statusCode >= 300 || r.bodyBytes.isEmpty) {
      debugPrint('[TTS] synthesize refused: ${r.statusCode}');
      return null;
    }
    return r.bodyBytes;
  }
}
