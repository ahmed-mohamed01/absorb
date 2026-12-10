// Fork-owned: text to speech on the book player's media session, so the
// lock screen, the notification and headset buttons drive it, and Android
// keeps the app in the foreground while it reads. Without that, an app whose
// screen is off loses the network about five seconds later (Android's
// background network block), every BookOrbit sentence fails and the phone's
// voice takes over. See FORK_NOTES.md.

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../utils/app_platform.dart';
import '../android_auto_service.dart';
import '../audio_player_service.dart';
import 'tts_session.dart';

/// Holds the media session's buttons in place of the book player. The
/// handler's hooks hand each press to it while it is set.
abstract class ForkMediaGuest {
  Future<void> play();
  Future<void> pause();
  Future<void> next();
  Future<void> previous();
  Future<void> click(MediaButton button);
}

class ForkMediaGuests {
  ForkMediaGuests._();

  /// The guest the handler's buttons go to; null when they are the book's.
  static ForkMediaGuest? current;
}

/// The session's state as the media session shows it. A sentence still on
/// its way counts as playing, so the wake lock is kept while it comes.
PlaybackState forkTtsPlaybackState({
  required bool playing,
  required bool waiting,
}) => PlaybackState(
  controls: [
    MediaControl.skipToPrevious,
    playing ? MediaControl.pause : MediaControl.play,
    MediaControl.skipToNext,
  ],
  systemActions: const {
    MediaAction.play,
    MediaAction.pause,
    MediaAction.playPause,
    MediaAction.skipToNext,
    MediaAction.skipToPrevious,
  },
  androidCompactActionIndices: const [0, 1, 2],
  processingState: playing && waiting
      ? AudioProcessingState.buffering
      : AudioProcessingState.ready,
  playing: playing,
);

/// What the lock screen says while [title] is read aloud.
MediaItem forkTtsMediaItem(String itemId, String title, {Uri? art}) =>
    MediaItem(
      id: 'fork-tts:$itemId',
      title: title,
      artist: kForkTtsNowPlaying,
      artUri: art,
    );

const kForkTtsNowPlaying = 'Reading aloud';

const _foreground = MethodChannel('absorb.fork/tts_foreground');

/// Whether the media session held nothing of the book player's before the
/// voice took it: no item, or a player that had stopped.
bool forkTtsNothingBefore(MediaItem? item, PlaybackState? state) =>
    item == null ||
    state == null ||
    state.processingState == AudioProcessingState.idle;

/// The book player's side of the media session, as the bridge uses it.
abstract class ForkMediaHost {
  PlaybackState get state;
  Stream<PlaybackState> get states;
  void setState(PlaybackState s);
  MediaItem? get item;
  Stream<MediaItem?> get items;
  void setItem(MediaItem? m);

  /// Pushes the book player's own state again, from its player.
  void refreshState();
  bool get bookPlaying;
  Listenable get bookPlayer;
}

class _PlayerHost implements ForkMediaHost {
  _PlayerHost(this._h);
  final AudioPlayerHandler _h;
  @override
  PlaybackState get state => _h.playbackState.value;
  @override
  Stream<PlaybackState> get states => _h.playbackState;
  @override
  void setState(PlaybackState s) => _h.playbackState.add(s);
  @override
  MediaItem? get item => _h.mediaItem.value;
  @override
  Stream<MediaItem?> get items => _h.mediaItem;
  @override
  void setItem(MediaItem? m) => _h.mediaItem.add(m);
  @override
  void refreshState() => _h.refreshPlaybackState();
  @override
  bool get bookPlaying => AudioPlayerService().isPlaying;
  @override
  Listenable get bookPlayer => AudioPlayerService();
}

class ForkTtsMediaBridge implements ForkMediaGuest {
  ForkTtsMediaBridge._(this._session, this._item, this._host);

  static ForkTtsMediaBridge? _now;

  /// The book player's media session; null before audio_service is up.
  @visibleForTesting
  static ForkMediaHost? Function() host = () {
    final h = AudioPlayerService.handler;
    return h == null ? null : _PlayerHost(h);
  };

  /// [session] reads book [itemId]: the media session follows it from the
  /// first time it plays.
  static void attach(
    ForkTtsSession session, {
    required String itemId,
    required String title,
  }) {
    final old = _now;
    if (old != null) detach(old._session);
    final h = host();
    if (h == null) return;
    final art = AppPlatform.isAndroid
        ? Uri.tryParse(AndroidAutoService.localCoverUri(itemId))
        : null;
    final b = _now = ForkTtsMediaBridge._(
      session,
      forkTtsMediaItem(itemId, title, art: art),
      h,
    );
    session.addListener(b._onSession);
    h.bookPlayer.addListener(b._onBookPlayer);
    // The app swiped away keeps its engine (and this session) alive behind
    // the foreground service: the voice stops rather than read to nobody.
    b._lifecycle = AppLifecycleListener(
      onDetach: () => unawaited(session.pause()),
    );
    b._onSession();
  }

  /// Reading stopped: the book player gets its media session back.
  static void detach(ForkTtsSession session) {
    final b = _now;
    if (b == null || !identical(b._session, session)) return;
    _now = null;
    session.removeListener(b._onSession);
    b._host.bookPlayer.removeListener(b._onBookPlayer);
    b._lifecycle?.dispose();
    b._lifecycle = null;
    b._release(restore: true);
  }

  final ForkTtsSession _session;
  final MediaItem _item;
  final ForkMediaHost _host;
  AppLifecycleListener? _lifecycle;
  bool _claimed = false;

  /// The book player's latest item, kept to give back.
  MediaItem? _bookItem;

  /// Every state the voice pushed, so a late echo of an older one is not
  /// taken for the book player's.
  final Expando<bool> _ours = Expando();
  PlaybackState? _pushed;
  (bool, bool)? _shown;
  bool _pending = false;
  final List<StreamSubscription<Object?>> _subs = [];

  void _onSession() {
    if (!_claimed) {
      if (_session.playing && !_host.bookPlaying) _claim();
      return;
    }
    if ((_session.playing, _session.waiting) != _shown) _push();
  }

  /// The book player starting takes its media session back (the reader
  /// pauses the voice meanwhile); stopping while the voice reads gives it
  /// to the voice again.
  void _onBookPlayer() {
    if (_claimed && _host.bookPlaying) {
      _release(restore: false);
    } else if (!_claimed && _session.playing && !_host.bookPlaying) {
      _claim();
    }
  }

  void _claim() {
    _claimed = true;
    _bookItem = _host.item;
    ForkMediaGuests.current = this;
    _push();
    // Whatever the book player pushes meanwhile (a timer refreshing its
    // notification, a book loaded) is put back to the voice's. Pushes are
    // folded into one, judged by what the session holds when it runs, so
    // pushes and their echoes can never chase each other.
    _subs
      ..add(
        _host.states.listen((s) {
          if (_ours[s] != true) _schedule();
        }),
      )
      ..add(
        _host.items.listen((m) {
          if (!identical(m, _item)) {
            _bookItem = m;
            _schedule();
          }
        }),
      );
    debugPrint('[TTS] on the media session');
  }

  void _schedule() {
    if (_pending) return;
    _pending = true;
    scheduleMicrotask(() {
      _pending = false;
      if (!_claimed) return;
      if (!identical(_host.item, _item) || !identical(_host.state, _pushed)) {
        _push();
      }
    });
  }

  void _push() {
    if (!_claimed) return;
    _shown = (_session.playing, _session.waiting);
    if (!identical(_host.item, _item)) _host.setItem(_item);
    final s = forkTtsPlaybackState(
      playing: _session.playing,
      waiting: _session.waiting,
    );
    _ours[s] = true;
    _host.setState(_pushed = s);
  }

  void _release({required bool restore}) {
    if (!_claimed) return;
    _claimed = false;
    _pending = false;
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    if (identical(ForkMediaGuests.current, this)) {
      ForkMediaGuests.current = null;
    }
    // The book's own item and state, as its player has them now: paused,
    // playing (it took over) or stopped.
    _host.setItem(_bookItem);
    _host.refreshState();
    // Nothing loaded: the voice's card and the foreground go too, as they
    // were before it read. A book's card stays.
    if (restore &&
        AppPlatform.isAndroid &&
        forkTtsNothingBefore(_bookItem, _host.state)) {
      unawaited(
        _foreground.invokeMethod<void>('release').catchError((Object e) {
          debugPrint('[TTS] foreground not released: $e');
        }),
      );
    }
    debugPrint('[TTS] off the media session (restored=$restore)');
  }

  @override
  Future<void> play() async => _session.play();

  @override
  Future<void> pause() => _session.pause();

  @override
  Future<void> next() => _session.skip(1);

  @override
  Future<void> previous() => _session.skip(-1);

  @override
  Future<void> click(MediaButton button) async {
    switch (button) {
      case MediaButton.next:
        await next();
      case MediaButton.previous:
        await previous();
      case MediaButton.media:
        _session.toggle();
    }
  }
}
