import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import '../../services/audio_player_service.dart';
import '../../utils/app_platform.dart';

// The shell reaches the player's route through this file, its one fork import.
export 'player_route.dart' show ForkExpandedCardRoute;

/// How far a page's floating switcher (Library's tabs, Stats' media pill)
/// sits above where upstream put it, to clear the player button that rises
/// above the nav bar on phones.
double forkNavPlayerClearance() => AppPlatform.lacksPhonePlugins ? 0 : 24;

/// Fork: the phone nav bar's button into the full player, raised over the
/// Absorbing tab's icon with the tab's label left under it
/// (`player_tab.dart` places it). It shows the book the
/// player would open - the loaded one, else the front Absorbing card - as a
/// square cover in a progress outline that runs clockwise from the top: a
/// moving wavy line while it plays, as Android's media controls draw it,
/// flat while paused. A small button on the cover's corner plays and pauses.
///
/// With nothing to open it draws nothing and lets taps through, so the
/// bar's own Absorbing icon shows.
class ForkNavPlayerButton extends StatefulWidget {
  final VoidCallback onOpen;
  final VoidCallback onPlayPause;
  final VoidCallback onLongPress;

  /// The item the player opens with nothing loaded (the front Absorbing
  /// card), from the shell, so the button shows the book the player opens.
  final Map<String, dynamic>? Function() frontItem;

  /// On the cover, so the player can grow out of it.
  final Key? coverKey;

  /// The cover's side; the outline and corner button go around it.
  final double coverSide;

  const ForkNavPlayerButton({
    super.key,
    required this.onOpen,
    required this.onPlayPause,
    required this.onLongPress,
    required this.frontItem,
    this.coverKey,
    this.coverSide = 60,
  });

  @override
  State<ForkNavPlayerButton> createState() => _ForkNavPlayerButtonState();
}

class _ForkNavPlayerButtonState extends State<ForkNavPlayerButton>
    with TickerProviderStateMixin {
  final _player = AudioPlayerService();

  // The wave's travel, running only while playing.
  late final AnimationController _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  // The wave's height: it settles flat on pause and rises again on play.
  late final AnimationController _amp = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );

  // Progress moves slowly; a coarse tick keeps the outline current without
  // a per-frame position stream.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _player.addListener(_onPlayer);
    _amp.value = _playing && !PlayerSettings.einkMode ? 1 : 0;
    _sync();
  }

  @override
  void dispose() {
    _player.removeListener(_onPlayer);
    _tick?.cancel();
    _phase.dispose();
    _amp.dispose();
    super.dispose();
  }

  bool get _playing => _player.hasBook && _player.isPlaying;

  void _onPlayer() {
    _sync();
    if (mounted) setState(() {});
  }

  void _sync() {
    final playing = _playing;
    if (playing && !PlayerSettings.einkMode) {
      if (!_phase.isAnimating) _phase.repeat();
      _amp.forward();
    } else if (PlayerSettings.einkMode) {
      _phase.stop();
      _amp.value = 0;
    } else {
      _amp.reverse().whenCompleteOrCancel(() {
        if (!_playing && _phase.isAnimating) _phase.stop();
      });
    }
    if (playing) {
      _tick ??= Timer.periodic(const Duration(seconds: 10), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryProvider>();
    final cs = Theme.of(context).colorScheme;
    String? itemId;
    String? coverUrl;
    double progress = 0;
    // The Library grid's cover URL (400 wide), so the cover comes from the
    // disk cache the grid already filled, offline too.
    if (_player.hasBook) {
      itemId = _player.currentItemId;
      coverUrl = lib.getCoverUrl(itemId, width: 400);
      if (coverUrl == null || coverUrl.isEmpty) {
        coverUrl = _player.currentCoverUrl;
      }
      final total = _player.totalDuration;
      if (total > 0) {
        progress = _player.position.inMilliseconds / 1000 / total;
      }
    } else {
      final item = widget.frontItem();
      itemId = item?['id'] as String?;
      coverUrl = lib.getCoverUrl(itemId, width: 400);
      progress = lib.getProgress(itemId);
    }
    if (itemId == null) return const SizedBox.shrink();

    final playing = _playing;
    final barBg =
        NavigationBarTheme.of(context).backgroundColor ?? cs.surfaceContainer;
    final blank = ColoredBox(color: cs.surfaceContainerHighest);
    final cover = coverUrl == null || coverUrl.isEmpty
        ? blank
        : CachedNetworkImage(
            imageUrl: coverUrl,
            fit: BoxFit.cover,
            memCacheWidth: 160,
            fadeInDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
            useOldImageOnUrlChange: true,
            placeholder: (_, __) => blank,
            errorWidget: (_, __, ___) => ColoredBox(
              color: cs.surfaceContainerHighest,
              child: Icon(
                Icons.headphones_rounded,
                size: 22,
                color: cs.onSurfaceVariant,
              ),
            ),
          );

    final side = widget.coverSide;
    const gap = 3.0; // cover edge to outline
    const stroke = 2.5;
    const pad = gap + stroke + _WavyOutlinePainter.waveHeight;
    final ring = side + pad * 2;
    final badge = (side * 0.5).clamp(18.0, 30.0);
    // Room around the ring for the badge's hit area, which straddles a top
    // corner.
    final hit = badge + 18;
    final o = hit / 2;
    // Mostly on the cover, over its top-left corner, out of the way of the
    // played line, which starts at the top centre and runs clockwise. Near
    // the end the line reaches that corner, so it moves to the top-right.
    final inset = badge * 0.3;
    final right = progress >= 0.8;
    final badgeCentre = Offset(
      right ? o + ring - pad - inset : o + pad + inset,
      o + pad + inset,
    );
    return SizedBox(
      width: ring + o * 2,
      height: ring + o,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: o,
            top: o,
            width: ring,
            height: ring,
            child: Semantics(
              button: true,
              label: _player.currentTitle,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onOpen,
                onLongPress: widget.onLongPress,
                // The wave repaints every frame while playing; its own layer
                // keeps that from repainting the shell around it.
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_phase, _amp]),
                    builder: (_, child) => CustomPaint(
                      foregroundPainter: _WavyOutlinePainter(
                        progress: progress.clamp(0.0, 1.0),
                        phase: _phase.value,
                        amplitude: _amp.value,
                        color: cs.primary,
                        track: cs.onSurface.withValues(alpha: 0.22),
                        stroke: stroke,
                        radius: 8 + gap,
                      ),
                      child: child,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(pad),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 10,
                              offset: Offset(0, 3),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          key: widget.coverKey,
                          borderRadius: BorderRadius.circular(8),
                          child: cover,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Play/pause on a top corner of the cover, with a larger hit
          // area than it draws.
          AnimatedPositioned(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOutCubic,
            left: badgeCentre.dx - o,
            top: badgeCentre.dy - o,
            width: hit,
            height: hit,
            child: Semantics(
              button: true,
              label: playing ? 'Pause' : 'Play',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onPlayPause,
                child: Center(
                  child: Container(
                    width: badge,
                    height: badge,
                    decoration: BoxDecoration(
                      color: cs.primary,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: barBg, width: 2),
                    ),
                    child: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      size: badge - 8,
                      color: cs.onPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A rounded-square outline: the played share from the top centre,
/// clockwise, as a wave of [amplitude] (0 flat, 1 full) moving with [phase],
/// and the rest as a faint straight track.
class _WavyOutlinePainter extends CustomPainter {
  final double progress;
  final double phase;
  final double amplitude;
  final Color color;
  final Color track;
  final double stroke;
  final double radius;

  _WavyOutlinePainter({
    required this.progress,
    required this.phase,
    required this.amplitude,
    required this.color,
    required this.track,
    required this.stroke,
    required this.radius,
  });

  static const waveHeight = 1.6;
  static const _wavelength = 9.0;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2 + waveHeight);
    final r = Radius.circular(radius);
    // Starts at the top centre and runs clockwise.
    final path = Path()
      ..moveTo(rect.center.dx, rect.top)
      ..lineTo(rect.right - radius, rect.top)
      ..arcToPoint(Offset(rect.right, rect.top + radius), radius: r)
      ..lineTo(rect.right, rect.bottom - radius)
      ..arcToPoint(Offset(rect.right - radius, rect.bottom), radius: r)
      ..lineTo(rect.left + radius, rect.bottom)
      ..arcToPoint(Offset(rect.left, rect.bottom - radius), radius: r)
      ..lineTo(rect.left, rect.top + radius)
      ..arcToPoint(Offset(rect.left + radius, rect.top), radius: r)
      ..close();
    final metric = path.computeMetrics().first;
    final total = metric.length;
    final played = total * progress;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    if (played < total) {
      canvas.drawPath(metric.extractPath(played, total), paint..color = track);
    }
    if (played <= 0) return;

    final amp = waveHeight * amplitude;
    if (amp < 0.05) {
      canvas.drawPath(metric.extractPath(0, played), paint..color = color);
      return;
    }
    // The wave rides the outline's normal, travelling forward.
    final wave = Path();
    for (double d = 0; d <= played; d += 1) {
      final t = metric.getTangentForOffset(d)!;
      final n = Offset(-t.vector.dy, t.vector.dx);
      final h = amp * math.sin(2 * math.pi * (d / _wavelength - phase));
      // Tapered at both ends, so it leaves the start and meets the track
      // cleanly.
      final taper = math.min(1.0, math.min(d, played - d) / 4);
      final p = t.position + n * (h * taper);
      d == 0 ? wave.moveTo(p.dx, p.dy) : wave.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(wave, paint..color = color);
  }

  @override
  bool shouldRepaint(_WavyOutlinePainter old) =>
      old.progress != progress ||
      old.phase != phase ||
      old.amplitude != amplitude ||
      old.color != color ||
      old.track != track;
}
