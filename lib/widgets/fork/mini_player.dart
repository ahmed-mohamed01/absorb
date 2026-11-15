import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/library_provider.dart';
import '../../services/audio_player_service.dart';
import '../../services/chromecast_service.dart';
import '../../utils/app_platform.dart';
import '../../utils/duration_format.dart';
import 'player_route.dart';

export 'player_route.dart' show ForkExpandedCardRoute, ForkPlayerAnchor;

/// The card under [key] (a [ForkMiniPlayer]'s), for the full player to morph
/// from, or null when it isn't laid out on screen.
ForkPlayerAnchor? forkMiniPlayerAnchor(GlobalKey key) {
  final state = key.currentState;
  return state is _ForkMiniPlayerState ? state._anchor() : null;
}

/// How far toasts sit higher on phones, to clear the mini player.
double forkToastLift() =>
    AppPlatform.lacksPhonePlugins ? 0 : ForkMiniPlayer.height + 12;

/// Fork: the phone shell's mini player, a card above the nav bar in place of
/// the Absorbing tab (`player_tab.dart` places it). It shows the book the
/// full player would open (the loaded one, else the front Absorbing card)
/// with back, play/pause and forward, and a progress line on its bottom
/// edge. A tap anywhere but a button, or a swipe up, opens the full player,
/// whose frame grows out of the card's and shrinks back into it, the cover
/// flying between the two; a swipe up draws that morph under the finger
/// ([ForkPlayerMorphPreview]) and hands it to the player's route. It
/// hides with the nav bar when scrolling down.
///
/// With nothing to open it takes no room.
class ForkMiniPlayer extends StatefulWidget {
  final VoidCallback onOpen;
  final VoidCallback onPlayPause;

  /// The item the player opens with nothing loaded (the front Absorbing
  /// card), from the shell, so the card shows the book the player opens.
  final Map<String, dynamic>? Function() frontItem;

  /// Whether a swipe up may open the player now.
  final bool Function() canOpen;

  /// Opens the player from where a swipe up left the morph, at its speed
  /// (route values a second).
  final void Function(double at, double velocity) onOpenAt;

  const ForkMiniPlayer({
    super.key,
    required this.onOpen,
    required this.onPlayPause,
    required this.frontItem,
    required this.canOpen,
    required this.onOpenAt,
  });

  static const double height = 64;

  @override
  State<ForkMiniPlayer> createState() => _ForkMiniPlayerState();
}

class _ForkMiniPlayerState extends State<ForkMiniPlayer>
    with SingleTickerProviderStateMixin {
  final _player = AudioPlayerService();
  final _cast = ChromecastService();
  int _back = 10;
  int _forward = 30;
  bool _speedAdjusted = true;
  String? _skipLib;

  final _cardKey = GlobalKey();
  final _coverKey = GlobalKey();

  /// The cover as last built, at the full player's size, for it to fly.
  Widget _flightImage = const SizedBox();

  /// A swipe up's share of the morph, drawn by [_preview] until it hands
  /// over to the player's route.
  late final AnimationController _drag = AnimationController(vsync: this);
  OverlayEntry? _preview;
  ForkPlayerAnchor? _dragAnchor;
  double _dragSpan = 1;

  /// The swipe's speed in morph values a second, smoothed.
  double _dragSpeed = 0;
  Duration? _lastMove;

  /// Where the swipe hands over even with the finger still moving: just
  /// before the player's content starts to show, which the preview can't.
  static const _handOver = 0.45;

  void _swipeUpdate(DragUpdateDetails d) {
    final dy = d.primaryDelta ?? 0;
    // Easing back from the last swipe: this one starts once it has.
    if (_drag.isAnimating) return;
    if (_preview == null) {
      if (dy >= 0 || !widget.canOpen()) return;
      final anchor = _anchor();
      if (anchor == null) return;
      _dragAnchor = anchor;
      _dragSpan = ForkPlayerMorphPreview.span(
        anchor,
        MediaQuery.sizeOf(context),
      );
      _drag.value = 0;
      _dragSpeed = 0;
      _lastMove = null;
      _preview = OverlayEntry(
        builder: (_) => ForkPlayerMorphPreview(anchor: anchor, t: _drag),
      );
      Overlay.of(context, rootOverlay: true).insert(_preview!);
    }
    final step = -dy / _dragSpan;
    final now = d.sourceTimeStamp;
    if (now != null && _lastMove != null && now > _lastMove!) {
      final v = step / ((now - _lastMove!).inMicroseconds / 1e6);
      _dragSpeed = _dragSpeed * 0.6 + v * 0.4;
    }
    _lastMove = now;
    _drag.value = (_drag.value + step).clamp(0.0, 1.0);
    if (_drag.value >= _handOver) _handOff(_dragSpeed);
  }

  void _swipeEnd(double vy, {bool cancelled = false}) {
    if (_preview == null || _dragAnchor == null) return;
    final v = -vy / _dragSpan;
    // A cancelled swipe (something else took the screen) always goes back.
    if (!cancelled && (v > 0.8 || (v > -0.8 && _drag.value > 0.25))) {
      _handOff(v);
    } else {
      // Not far or fast enough: back into the card.
      _drag
          .animateBack(
            0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          )
          .whenCompleteOrCancel(_removePreview);
    }
  }

  void _handOff(double velocity) {
    if (_dragAnchor == null) return;
    _dragAnchor = null;
    widget.onOpenAt(_drag.value, velocity.clamp(0.5, 8.0));
    // The route paints from the next frame; the preview goes after it.
    WidgetsBinding.instance.addPostFrameCallback((_) => _removePreview());
  }

  void _removePreview() {
    _preview
      ?..remove()
      ..dispose();
    _preview = null;
    _dragAnchor = null;
    if (mounted) _drag.value = 0;
  }

  ForkPlayerAnchor? _anchor() {
    if (!mounted) return null;
    Rect? rect(GlobalKey k) {
      final box = k.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return null;
      return box.localToGlobal(Offset.zero) & box.size;
    }

    final card = rect(_cardKey);
    final cover = rect(_coverKey);
    final screen = MediaQuery.sizeOf(context);
    // Off screen, or measured before a rotation the card hasn't been laid
    // out for yet (it sits under the player).
    if (card == null ||
        cover == null ||
        card.bottom > screen.height + 1 ||
        card.right > screen.width + 1) {
      return null;
    }
    return ForkPlayerAnchor(
      card: card,
      cover: cover,
      radius: 10,
      coverImage: _flightImage,
    );
  }

  // The line and time left move slowly; a one second tick keeps them
  // current without a per-frame position stream.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _player.addListener(_onPlayer);
    _cast.addListener(_onPlayer);
    PlayerSettings.settingsChanged.addListener(_loadSkips);
    _loadSkips();
    _syncTick();
  }

  @override
  void dispose() {
    _player.removeListener(_onPlayer);
    _cast.removeListener(_onPlayer);
    PlayerSettings.settingsChanged.removeListener(_loadSkips);
    _tick?.cancel();
    _preview
      ?..remove()
      ..dispose();
    _preview = null;
    _drag.dispose();
    super.dispose();
  }

  void _onPlayer() {
    _syncTick();
    if (_player.currentLibraryId != _skipLib) _loadSkips();
    if (mounted) setState(() {});
  }

  void _syncTick() {
    if ((_player.hasBook && _player.isPlaying) ||
        (_cast.isCasting && _cast.isPlaying)) {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _tick?.cancel();
      _tick = null;
    }
  }

  void _loadSkips() {
    final libId = _player.currentLibraryId;
    _skipLib = libId;
    PlayerSettings.getEffectiveBackSkip(libraryId: libId).then((v) {
      if (mounted && v != _back) setState(() => _back = v);
    });
    PlayerSettings.getEffectiveForwardSkip(libraryId: libId).then((v) {
      if (mounted && v != _forward) setState(() => _forward = v);
    });
    // Time left as the full player shows it.
    PlayerSettings.getSpeedAdjustedTime().then((v) {
      if (mounted && v != _speedAdjusted) setState(() => _speedAdjusted = v);
    });
  }

  IconData _skipIcon(int s, bool forward) => forward
      ? switch (s) {
          5 => Icons.forward_5_rounded,
          10 => Icons.forward_10_rounded,
          30 => Icons.forward_30_rounded,
          _ => Icons.rotate_right_rounded,
        }
      : switch (s) {
          5 => Icons.replay_5_rounded,
          10 => Icons.replay_10_rounded,
          30 => Icons.replay_30_rounded,
          _ => Icons.rotate_left_rounded,
        };

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final cs = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context)!;
    final casting = _cast.isCasting && _cast.castingItemId != null;
    final loaded = casting || _player.hasBook;
    String? itemId;
    String? coverUrl;
    String? title;
    String? author;
    double progress = 0;
    double? left;
    // The Library grid's cover URL (400 wide), so the cover comes from the
    // disk cache the grid already filled, offline too.
    if (casting) {
      // Casting stops the local player: the card follows the cast.
      itemId = _cast.castingItemId;
      coverUrl = lib.getCoverUrl(itemId, width: 400);
      if (coverUrl == null || coverUrl.isEmpty)
        coverUrl = _cast.castingCoverUrl;
      title = _cast.castingTitle;
      author = _cast.castingAuthor;
      final total = _cast.castingDuration;
      if (total > 0) {
        final pos = _cast.castPosition.inMilliseconds / 1000;
        progress = pos / total;
        left = (total - pos).clamp(0, total).toDouble();
      }
    } else if (loaded) {
      itemId = _player.currentItemId;
      coverUrl = lib.getCoverUrl(itemId, width: 400);
      if (coverUrl == null || coverUrl.isEmpty) {
        coverUrl = _player.currentCoverUrl;
      }
      title = _player.currentTitle;
      author = _player.currentAuthor;
      final total = _player.totalDuration;
      if (total > 0) {
        final pos = _player.position.inMilliseconds / 1000;
        progress = pos / total;
        final speed = _speedAdjusted && _player.speed > 0 ? _player.speed : 1.0;
        left = (total - pos).clamp(0, total) / speed;
      }
    } else {
      final item = widget.frontItem();
      itemId = item?['id'] as String?;
      coverUrl = lib.getCoverUrl(itemId, width: 400);
      final meta = (item?['media'] as Map?)?['metadata'] as Map?;
      final episode = item?['recentEpisode'] as Map?;
      final episodeId = episode?['id'] as String?;
      if (itemId != null && episodeId != null) {
        // A podcast episode: its own progress and title, under the show's.
        progress = lib.getEpisodeProgress(itemId, episodeId);
        title = episode?['title'] as String?;
        author = meta?['title'] as String?;
      } else {
        progress = lib.getProgress(itemId);
        title = meta?['title'] as String?;
        author = meta?['authorName'] as String?;
      }
    }
    // Arriving or leaving, the card grows and shrinks rather than jumping.
    if (itemId == null) {
      return const AnimatedSize(
        duration: Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        child: SizedBox(width: double.infinity),
      );
    }

    final playing = casting ? _cast.isPlaying : loaded && _player.isPlaying;
    final sub = [
      if (author != null && author.isNotEmpty) author,
      if (left != null) l.nowPlayingTimeLeft(formatHm(left)),
    ].join(' · ');
    final blank = ColoredBox(color: cs.surfaceContainerHighest);
    final cover = coverUrl == null || coverUrl.isEmpty
        ? blank
        : CachedNetworkImage(
            imageUrl: coverUrl,
            fit: BoxFit.cover,
            memCacheWidth: 144,
            fadeInDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
            useOldImageOnUrlChange: true,
            placeholder: (_, __) => blank,
            errorWidget: (_, __, ___) => ColoredBox(
              color: cs.surfaceContainerHighest,
              child: Icon(
                Icons.headphones_rounded,
                size: 20,
                color: cs.onSurfaceVariant,
              ),
            ),
          );
    final fg = cs.onSurface.withValues(alpha: 0.85);
    // Sharp at the full player's size, from the same cached file.
    _flightImage = coverUrl == null || coverUrl.isEmpty
        ? blank
        : CachedNetworkImage(
            imageUrl: coverUrl,
            fit: BoxFit.cover,
            memCacheWidth: 720,
            fadeInDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
            placeholder: (_, __) => cover,
            errorWidget: (_, __, ___) => cover,
          );
    // A disabled skip button takes its tap, so it doesn't open the player.
    Widget skip(bool forward) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: IconButton(
        onPressed: !loaded
            ? null
            : casting
            ? () => forward
                  ? _cast.skipForward(_forward)
                  : _cast.skipBackward(_back)
            : () => forward
                  ? _player.skipForward(_forward)
                  : _player.skipBackward(_back),
        icon: Icon(_skipIcon(forward ? _forward : _back, forward), size: 28),
        color: fg,
        tooltip: '',
      ),
    );

    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onOpen,
          onVerticalDragUpdate: _swipeUpdate,
          onVerticalDragEnd: (d) => _swipeEnd(d.primaryVelocity ?? 0),
          onVerticalDragCancel: () => _swipeEnd(0, cancelled: true),
          child: Semantics(
            button: true,
            label: title,
            child: Container(
              key: _cardKey,
              height: ForkMiniPlayer.height,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 8),
                      ClipRRect(
                        key: _coverKey,
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(width: 48, height: 48, child: cover),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: cs.onSurface,
                              ),
                            ),
                            if (sub.isNotEmpty)
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      skip(false),
                      Semantics(
                        button: true,
                        label: playing ? 'Pause' : 'Play',
                        child: GestureDetector(
                          onTap: casting
                              ? _cast.togglePlayPause
                              : widget.onPlayPause,
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: cs.onSurface,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 28,
                              color: cs.surface,
                            ),
                          ),
                        ),
                      ),
                      skip(true),
                      const SizedBox(width: 4),
                    ],
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 3,
                    child: LinearProgressIndicator(
                      value: progress.clamp(0.0, 1.0),
                      color: cs.primary,
                      backgroundColor: cs.onSurface.withValues(alpha: 0.12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fork: the phone shell's bottom layers, the mini player over the nav bar,
/// sliding away and back with [shown] (the nav's hide-on-scroll) whole,
/// not clipped. The area they take shrinks with [shown], so pages get the
/// room back as upstream's clipped bar gave it; within it the card travels
/// its own height plus the bar's, so it slides over the bar on the way out,
/// and the bar its own height.
class ForkBottomLayers extends MultiChildRenderObjectWidget {
  final Animation<double> shown;

  ForkBottomLayers({
    super.key,
    required this.shown,
    required Widget card,
    required Widget nav,
  }) : super(children: [nav, card]);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBottomLayers(shown);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderBottomLayers).shown = shown;
}

class _LayerData extends ContainerBoxParentData<RenderBox> {}

class _RenderBottomLayers extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _LayerData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _LayerData> {
  _RenderBottomLayers(this._shown);

  Animation<double> _shown;
  set shown(Animation<double> value) {
    if (value == _shown) return;
    if (attached) _shown.removeListener(markNeedsLayout);
    _shown = value;
    if (attached) _shown.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _shown.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _shown.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _LayerData) child.parentData = _LayerData();
  }

  @override
  void performLayout() {
    final nav = firstChild!;
    final card = childAfter(nav)!;
    final width = constraints.maxWidth;
    final inner = BoxConstraints(minWidth: width, maxWidth: width);
    nav.layout(inner, parentUsesSize: true);
    card.layout(inner, parentUsesSize: true);
    final v = _shown.value.clamp(0.0, 1.0);
    final m = card.size.height;
    final n = nav.size.height;
    (card.parentData! as _LayerData).offset = Offset.zero;
    (nav.parentData! as _LayerData).offset = Offset(0, m * v);
    size = constraints.constrain(Size(width, (m + n) * v));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
