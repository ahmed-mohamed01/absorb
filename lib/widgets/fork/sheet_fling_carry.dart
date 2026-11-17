import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'sheet_fling_carry_logic.dart';

/// Carries a fast upward fling through a snapping [DraggableScrollableSheet]
/// into its list.
///
/// With `snap: true` the sheet's snap animation ends at the top with no
/// speed left, so a quick swipe opens the sheet and stops; scrolling the
/// content needs a second swipe. This remembers the release speed and, once
/// the sheet reaches its max size, flings the list with it.
///
/// [scrollController] is the controller the sheet hands its builder.
Widget carrySheetFling(Widget child, ScrollController scrollController) =>
    _SheetFlingCarry(scrollController: scrollController, child: child);

class _SheetFlingCarry extends StatefulWidget {
  const _SheetFlingCarry({required this.scrollController, required this.child});

  final ScrollController scrollController;
  final Widget child;

  @override
  State<_SheetFlingCarry> createState() => _SheetFlingCarryState();
}

class _SheetFlingCarryState extends State<_SheetFlingCarry> {
  // Fingers currently on the sheet. The carry waits until all are up, so it
  // never cuts off a finger that is still dragging.
  final Set<int> _pointers = {};
  VelocityTracker? _tracker;
  int? _tracked;
  bool _multiTouch = false;
  bool _grewThisGesture = false;
  double? _extent;
  double? _maxExtent;
  double? _pendingVelocity;

  bool get _atMax =>
      _extent != null &&
      _maxExtent != null &&
      sheetAtMax(_extent!, _maxExtent!);

  void _onDown(PointerDownEvent e) {
    _pendingVelocity = null;
    if (_pointers.isNotEmpty) {
      _multiTouch = true;
      _pointers.add(e.pointer);
      return;
    }
    _pointers.add(e.pointer);
    _tracked = e.pointer;
    _multiTouch = false;
    _grewThisGesture = false;
    _tracker = VelocityTracker.withKind(e.kind)
      ..addPosition(e.timeStamp, e.position);
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer != _tracked) return;
    _tracker?.addPosition(e.timeStamp, e.position);
  }

  void _onUp(PointerUpEvent e) {
    final tracker = e.pointer == _tracked ? _tracker : null;
    _release(e.pointer);
    if (tracker == null || _pointers.isNotEmpty) return;
    // Finger moving up is a negative dy; the list scrolls forward with a
    // positive velocity.
    _pendingVelocity = sheetCarryVelocity(
      upwardSpeed: -tracker.getVelocity().pixelsPerSecond.dy,
      grewSheet: _grewThisGesture,
      atMax: _atMax,
      multiTouch: _multiTouch,
    );
  }

  void _onCancel(PointerCancelEvent e) => _release(e.pointer);

  void _release(int pointer) {
    _pointers.remove(pointer);
    if (pointer == _tracked) {
      _tracked = null;
      _tracker = null;
    }
  }

  bool _onExtent(DraggableScrollableNotification n) {
    final previous = _extent;
    _extent = n.extent;
    _maxExtent = n.maxExtent;
    if (_pointers.isNotEmpty && previous != null && n.extent > previous) {
      _grewThisGesture = true;
    }
    final velocity = _pendingVelocity;
    if (velocity == null) return false;
    if (previous != null && n.extent < previous) {
      _pendingVelocity = null;
    } else if (_atMax) {
      _pendingVelocity = null;
      // The sheet's snap tick hands the list a near-zero ballistic right
      // after this notification; replace it once the frame is done.
      WidgetsBinding.instance.addPostFrameCallback((_) => _fling(velocity));
    }
    return false;
  }

  void _fling(double velocity) {
    if (!mounted || _pointers.isNotEmpty || !_atMax) return;
    final sc = widget.scrollController;
    if (!sc.hasClients) return;
    final position = sc.position;
    if (position is ScrollPositionWithSingleContext) {
      position.goBallistic(velocity);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onCancel,
      child: NotificationListener<DraggableScrollableNotification>(
        onNotification: _onExtent,
        child: widget.child,
      ),
    );
  }
}
