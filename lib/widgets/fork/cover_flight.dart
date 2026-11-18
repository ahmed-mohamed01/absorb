import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

import '../../services/player_settings.dart';
import 'motion.dart';
import 'sheet_opening.dart';

/// A cover that flies from the tile tapped to the book sheet it opens, and
/// back to the tile when the sheet closes.
///
/// Flutter's [Hero] only flies between full pages, and the book opens in a
/// sheet. A [CoverFlightSource] around a tile's cover marks where a flight
/// starts; [CoverFlight.launch] on tap says which book is about to open; the
/// sheet's [CoverFlightTarget] takes the flight when it is built in time.
/// The flying cover follows the sheet's own slide frame by frame, so it lands
/// exactly on the sheet's cover as the sheet settles; the two covers are then
/// swapped in the same frame, so nothing appears or jumps.
abstract final class CoverFlight {
  static ({_CoverFlightSourceState source, DateTime at})? _pending;

  /// The book whose cover is flying, hidden at both ends meanwhile.
  static final inAir = ValueNotifier<String?>(null);

  /// Call from a tile's tap, with the tile's [context], when it opens
  /// [itemId]'s sheet. The flight starts from the [CoverFlightSource] in that
  /// tile, so a book shown twice flies from the one tapped.
  /// In e-ink mode nothing flies; the sheet's cover just shows in place.
  /// Nor when the sheet grows out of the tapped cover (Settings > Appearance
  /// > Sheet opening): the flight follows a slide, so it would cross the
  /// growing sheet rather than land with it.
  static void launch(BuildContext context, String itemId) {
    if (PlayerSettings.einkMode || forkSheetGrowsNow) {
      _pending = null;
      return;
    }
    _CoverFlightSourceState? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement &&
          e.state is _CoverFlightSourceState &&
          (e.state as _CoverFlightSourceState).widget.itemId == itemId) {
        found = e.state as _CoverFlightSourceState;
        return;
      }
      e.visitChildren(visit);
    }

    context.visitChildElements(visit);
    _pending = found == null ? null : (source: found!, at: DateTime.now());
  }

  static _CoverFlightSourceState? _take(String itemId) {
    final p = _pending;
    _pending = null;
    if (p == null || p.source.widget.itemId != itemId || !p.source.mounted) return null;
    // The sheet waits up to 300 ms for its data; anything much later is
    // another way in to the same book.
    if (DateTime.now().difference(p.at) > const Duration(seconds: 2)) return null;
    return p.source;
  }
}

/// Marks a tile's cover as where a [CoverFlight] starts and ends. [flying]
/// is what flies: the cover image, without the tile's badges.
class CoverFlightSource extends StatefulWidget {
  final String itemId;
  final double borderRadius;
  final WidgetBuilder flying;
  final Widget child;

  const CoverFlightSource({
    super.key,
    required this.itemId,
    required this.borderRadius,
    required this.flying,
    required this.child,
  });

  @override
  State<CoverFlightSource> createState() => _CoverFlightSourceState();
}

class _CoverFlightSourceState extends State<CoverFlightSource> {
  Rect? get rect => _globalRect(context);

  /// Still the tile this flight left from: mounted, and not reused since
  /// for another book.
  bool shows(String itemId) => mounted && widget.itemId == itemId;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
        valueListenable: CoverFlight.inAir,
        child: widget.child,
        builder: (_, flying, child) =>
            Opacity(opacity: flying == widget.itemId ? 0 : 1, child: child),
      );
}

Rect? _globalRect(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// The sheet's cover a [CoverFlight] lands on. [borderRadius] is the
/// cover's own, which the flying cover takes on.
class CoverFlightTarget extends StatefulWidget {
  final String itemId;
  final double borderRadius;
  final List<BoxShadow> shadows;
  final Widget child;

  const CoverFlightTarget({
    super.key,
    required this.itemId,
    required this.borderRadius,
    this.shadows = const [],
    required this.child,
  });

  @override
  State<CoverFlightTarget> createState() => _CoverFlightTargetState();
}

class _CoverFlightTargetState extends State<CoverFlightTarget> with SingleTickerProviderStateMixin {
  _CoverFlightSourceState? _source;
  Animation<double>? _route;

  /// What the flying cover follows: the sheet's slide, or, for a cover built
  /// once the sheet was already on its way, a clock of its own.
  Animation<double>? _flightOf;
  AnimationController? _clock;

  /// Built too late to ride the sheet's slide.
  bool _late = false;
  OverlayEntry? _entry;
  bool _hidden = false;
  bool _decided = false;

  /// Where the tile was when last seen, so a tile scrolled away or reused
  /// mid-flight doesn't take the flying cover with it.
  Rect? _lastFrom;
  double _fromRadius = 0;

  /// Where this cover was when the flight landed on it.
  Rect? _landedAt;
  bool _endScheduled = false;

  @override
  void initState() {
    super.initState();
    _source = CoverFlight._take(widget.itemId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_decided) return;
    _decided = true;
    if (_source == null) return;
    // A cover built once the sheet is well on its way can't ride its slide.
    // A book not loaded yet opens on its skeleton, and its cover is only
    // built once the page arrives, with the sheet up or nearly so; it then
    // flies on its own clock instead, so the first open of a book flies too.
    final route = ModalRoute.of(context)?.animation;
    if (!_canFly(route)) {
      if (!_canFlyLate(route)) {
        _source = null;
        return;
      }
      _late = true;
    }
    // Hidden from the first frame; the flight starts once this has a place.
    _hidden = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  static bool _canFly(Animation<double>? route) =>
      route != null && route.status == AnimationStatus.forward && route.value <= 0.15;

  static bool _canFlyLate(Animation<double>? route) =>
      route != null && (route.status == AnimationStatus.forward || route.status == AnimationStatus.completed);

  void _start() {
    if (!mounted) return;
    final route = ModalRoute.of(context)?.animation;
    final source = _source;
    final from = source != null && source.shows(widget.itemId) ? source.rect : null;
    final to = _globalRect(context);
    if (route == null || from == null || to == null || !(_late ? _canFlyLate(route) : _canFly(route))) {
      _land();
      return;
    }
    _lastFrom = from;
    _fromRadius = source!.widget.borderRadius;
    _route = route..addStatusListener(_onStatus);
    if (_late) {
      _clock = AnimationController(vsync: this, duration: Motion.long)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _land();
        })
        ..forward();
    }
    _flightOf = _clock ?? route;
    CoverFlight.inAir.value = widget.itemId;
    final flying = _source!.widget.flying;
    _entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: ValueListenableBuilder<String?>(
          valueListenable: CoverFlight.inAir,
          builder: (_, inAir, __) => inAir != widget.itemId
              ? const SizedBox.shrink()
              : AnimatedBuilder(animation: _flightOf!, builder: (context, _) => _flight(context, _flightOf!, flying)),
        ),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(_entry!);
  }

  void _onStatus(AnimationStatus status) {
    switch (status) {
      case AnimationStatus.completed:
        // A cover on its own clock lands when that runs out.
        if (_clock?.isAnimating ?? false) {
          _landedAt = mounted ? _globalRect(context) : null;
        } else {
          _land();
        }
      case AnimationStatus.reverse:
        // Closing: fly back to the tile if it's still there to fly to, and
        // only from a sheet still in place. A sheet swiped down is already
        // off the screen with its cover, which would then shoot back up from
        // the bottom; the tile is in view all along, so nothing needs to fly.
        // The book sheet is dragged down by its own sheet, not its route,
        // which only starts closing once the sheet is nearly gone, so where
        // the cover is now says whether it is in place.
        final now = mounted ? _globalRect(context) : null;
        final landed = _landedAt;
        final settled = (_route?.value ?? 0) > 0.95 &&
            now != null &&
            landed != null &&
            (now.center - landed.center).distance < 24;
        _clock?.stop();
        if (settled && _source?.shows(widget.itemId) == true && _entry != null) {
          _flightOf = _route;
          setState(() => _hidden = true);
          CoverFlight.inAir.value = widget.itemId;
        } else {
          _end();
        }
      case AnimationStatus.dismissed:
        _end();
      case AnimationStatus.forward:
        break;
    }
  }

  /// The flying cover is over this one: show this one instead.
  void _land() {
    if (mounted && _route?.status == AnimationStatus.completed) _landedAt = _globalRect(context);
    if (CoverFlight.inAir.value == widget.itemId) CoverFlight.inAir.value = null;
    if (mounted && _hidden && !_disposing) setState(() => _hidden = false);
  }

  void _end() {
    _route?.removeStatusListener(_onStatus);
    _route = null;
    _clock?.dispose();
    _clock = null;
    _land();
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
  }

  /// The flying cover for this frame: laid out at its size of the moment
  /// rather than scaled, so a tall tile's cover and a square sheet cover
  /// trade shapes without stretching the picture.
  Widget _flight(BuildContext overlayContext, Animation<double> route, WidgetBuilder flying) {
    final source = _source;
    final live = source != null && source.shows(widget.itemId);
    final reverse = route.status == AnimationStatus.reverse;
    // Lost the tile on the way out: carry on from where it was and land as
    // usual. On the way back there is nowhere to go, so the sheet's own
    // cover shows again and leaves with the sheet.
    if (!live && reverse) _endSoon();
    final from = (live ? source.rect : null) ?? _lastFrom;
    final to = mounted ? _globalRect(context) : null;
    if (from == null || to == null) {
      _endSoon();
      return const SizedBox.shrink();
    }
    _lastFrom = from;
    final v = route.value;
    final t = reverse ? Motion.enter.transform(v) : Motion.slide.transform(v);
    final radius = lerpDouble(_fromRadius, widget.borderRadius, t)!;
    var rect = Rect.lerp(from, to, t)!;
    // The sheet's cover starts below the screen and rises with it; heading
    // straight for it would drag the cover down before it comes up. It mostly
    // holds the tile's height early on, letting go as the flight goes, so it
    // still lands exactly on the sheet's cover.
    final dip = rect.top - from.top;
    if (dip > 0) rect = rect.translate(0, -dip * (1 - t));
    return Stack(children: [
      Positioned.fromRect(
        rect: rect,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            boxShadow: [for (final s in widget.shadows) s.scale(t)],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: flying(overlayContext),
          ),
        ),
      ),
    ]);
  }

  /// Ends the flight after this frame, from a build that can't.
  void _endSoon() {
    if (_endScheduled) return;
    _endScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _endScheduled = false;
      _end();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  bool _disposing = false;

  @override
  void dispose() {
    _disposing = true;
    _end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Opacity(opacity: _hidden ? 0 : 1, child: widget.child);
}

/// Each tile's cover decode width, by the tile's state.
final _tileDecodeWidths = Expando<int>();

/// The width a tile's cover decodes at. The flying copy is laid out at a new
/// size every frame; at a decode width of its own each frame would miss the
/// image cache and decode the cover again (showing the loading cover until it
/// lands), so it keeps the tile's, which is already in memory.
int forkFlightDecodeWidth(Object tile, int width, {required bool flying}) {
  if (!flying) return _tileDecodeWidths[tile] = width;
  return _tileDecodeWidths[tile] ?? width;
}
