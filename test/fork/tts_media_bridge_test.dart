import 'dart:async';

import 'package:absorb/services/fork/tts_engines.dart';
import 'package:absorb/services/fork/tts_media_bridge.dart';
import 'package:absorb/services/fork/tts_session.dart';
import 'package:absorb/services/fork/tts_settings.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Holds every sentence until stopped, so the session stays playing.
class _Engine implements ForkTtsEngine {
  Completer<bool>? _c;
  @override
  Future<bool> speak(
    String text, {
    required ForkTtsWordCallback onWord,
    List<String> upcoming = const [],
  }) => (_c = Completer<bool>()).future;
  @override
  Future<void> stop() async {
    final c = _c;
    if (c != null && !c.isCompleted) c.complete(false);
  }

  @override
  double get pace => 0;
  @override
  bool get canPause => false;
  @override
  Future<void> pause() => stop();
  @override
  Future<void> resume() async {}
  @override
  Future<void> setVoice(ForkTtsVoice? voice) async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<List<ForkTtsVoice>> voices() async => const [];
  @override
  Future<void> preview(ForkTtsVoice voice, String sample) async {}
  @override
  Future<void> dispose() async {}
}

class _Handler extends BaseAudioHandler {}

/// The book player's side, on audio_service's own streams.
class _Host extends ChangeNotifier implements ForkMediaHost {
  final h = _Handler();
  int sets = 0;
  int refreshes = 0;
  bool playing = false;
  PlaybackState bookState = PlaybackState();

  @override
  PlaybackState get state => h.playbackState.value;
  @override
  Stream<PlaybackState> get states => h.playbackState;
  @override
  void setState(PlaybackState s) {
    // A push loop starves the event loop, so a settle would hang: fail fast.
    if (++sets > 50) throw StateError('push loop: $sets pushes');
    h.playbackState.add(s);
  }

  @override
  MediaItem? get item => h.mediaItem.value;
  @override
  Stream<MediaItem?> get items => h.mediaItem;
  @override
  void setItem(MediaItem? m) => h.mediaItem.add(m);
  @override
  void refreshState() {
    refreshes++;
    h.playbackState.add(bookState.copyWith(playing: playing));
  }

  @override
  bool get bookPlaying => playing;
  @override
  Listenable get bookPlayer => this;

  /// The book player starting or stopping.
  void setPlaying(bool v) {
    playing = v;
    notifyListeners();
  }
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('forkTtsPlaybackState', () {
    test('reading shows pause between previous and next sentence', () {
      final s = forkTtsPlaybackState(playing: true, waiting: false);
      expect(s.playing, isTrue);
      expect(s.processingState, AudioProcessingState.ready);
      expect(s.controls, [
        MediaControl.skipToPrevious,
        MediaControl.pause,
        MediaControl.skipToNext,
      ]);
      expect(s.androidCompactActionIndices, [0, 1, 2]);
      expect(
        s.systemActions,
        containsAll([MediaAction.skipToNext, MediaAction.skipToPrevious]),
      );
    });

    // A sentence on its way still counts as playing, so Android keeps the
    // wake lock and the foreground service while it comes.
    test('waiting for a sentence stays playing, as buffering', () {
      final s = forkTtsPlaybackState(playing: true, waiting: true);
      expect(s.playing, isTrue);
      expect(s.processingState, AudioProcessingState.buffering);
    });

    test('paused shows play and never goes idle', () {
      final s = forkTtsPlaybackState(playing: false, waiting: true);
      expect(s.playing, isFalse);
      expect(s.controls[1], MediaControl.play);
      // Idle would make audio_service stop its service.
      expect(s.processingState, AudioProcessingState.ready);
    });
  });

  test('the media item names the book and says it is read aloud', () {
    final m = forkTtsMediaItem('abc', 'A Book', art: Uri.parse('content://x'));
    expect(m.id, 'fork-tts:abc');
    expect(m.title, 'A Book');
    expect(m.artist, kForkTtsNowPlaying);
    expect(m.artUri, Uri.parse('content://x'));
    expect(m.duration, isNull);
  });

  group('forkTtsNothingBefore', () {
    final item = forkTtsMediaItem('b', 'Book');
    test('no book item, or a stopped player, means nothing to give back', () {
      expect(forkTtsNothingBefore(null, PlaybackState()), isTrue);
      expect(forkTtsNothingBefore(item, null), isTrue);
      expect(forkTtsNothingBefore(item, PlaybackState()), isTrue);
    });
    test('a paused book keeps its card', () {
      expect(
        forkTtsNothingBefore(
          item,
          PlaybackState(processingState: AudioProcessingState.ready),
        ),
        isFalse,
      );
    });
  });

  test('no guest holds the buttons until text to speech plays', () {
    expect(ForkMediaGuests.current, isNull);
  });

  group('ForkTtsMediaBridge', () {
    late _Host host;
    late ForkTtsSession session;
    final book = MediaItem(id: 'book', title: 'Audiobook');

    setUp(() {
      host = _Host();
      ForkTtsMediaBridge.host = () => host;
      session = ForkTtsSession(
        engine: _Engine(),
        onMark: (_, _, _) {},
        onSectionEnd: () async => false,
      )..load(['One.', 'Two.', 'Three.'], 0);
    });

    final realHost = ForkTtsMediaBridge.host;

    tearDown(() {
      ForkTtsMediaBridge.detach(session);
      session.dispose();
      ForkTtsMediaBridge.host = realHost;
    });

    test('takes the session when it plays and gives the book back', () async {
      host.setItem(book);
      host.bookState = PlaybackState(
        processingState: AudioProcessingState.ready,
      );
      host.h.playbackState.add(host.bookState);
      ForkTtsMediaBridge.attach(session, itemId: 'e', title: 'Ebook');
      expect(ForkMediaGuests.current, isNull);
      session.play();
      await _settle();
      expect(ForkMediaGuests.current, isNotNull);
      expect(host.item?.id, 'fork-tts:e');
      expect(host.state.playing, isTrue);

      ForkTtsMediaBridge.detach(session);
      await _settle();
      expect(ForkMediaGuests.current, isNull);
      expect(host.item, same(book));
      expect(host.refreshes, 1);
      expect(host.state.playing, isFalse);
    });

    // Two pushes from the book player in one turn (returning to the app
    // pushes its state and its item together) once made the put-back
    // listeners chase each other forever.
    test('pushes from the book player settle, never loop', () async {
      ForkTtsMediaBridge.attach(session, itemId: 'e', title: 'Ebook');
      session.play();
      await _settle();
      final before = host.sets;
      for (var i = 0; i < 3; i++) {
        host.h.playbackState.add(PlaybackState());
        host.h.mediaItem.add(book);
        host.h.playbackState.add(PlaybackState());
      }
      await _settle();
      expect(host.sets - before, lessThanOrEqualTo(3));
      expect(host.item?.id, 'fork-tts:e');
      expect(host.state.playing, isTrue);
      final settled = host.sets;
      await _settle();
      expect(host.sets, settled);
    });

    test(
      'the book player starting takes it back, stopping gives it back',
      () async {
        host.setItem(book);
        ForkTtsMediaBridge.attach(session, itemId: 'e', title: 'Ebook');
        session.play();
        await _settle();

        host.setPlaying(true);
        await _settle();
        expect(ForkMediaGuests.current, isNull);
        expect(host.item, same(book));
        expect(host.state.playing, isTrue);

        // The reader's play button pauses the book and plays the voice.
        host.setPlaying(false);
        await _settle();
        expect(ForkMediaGuests.current, isNotNull);
        expect(host.item?.id, 'fork-tts:e');
      },
    );

    test('a book loaded meanwhile is the one given back', () async {
      host.setItem(book);
      ForkTtsMediaBridge.attach(session, itemId: 'e', title: 'Ebook');
      session.play();
      await _settle();
      final other = MediaItem(id: 'other', title: 'Other');
      host.h.mediaItem.add(other);
      await _settle();
      expect(host.item?.id, 'fork-tts:e');
      ForkTtsMediaBridge.detach(session);
      expect(host.item, same(other));
    });

    test('buttons go to the voice while it holds the session', () async {
      ForkTtsMediaBridge.attach(session, itemId: 'e', title: 'Ebook');
      session.play();
      await _settle();
      final g = ForkMediaGuests.current!;
      await g.pause();
      expect(session.playing, isFalse);
      expect(host.state.playing, isFalse);
      await g.click(MediaButton.media);
      expect(session.playing, isTrue);
      await g.next();
      expect(session.index, 1);
      await g.previous();
      expect(session.index, 0);
    });
  });
}
