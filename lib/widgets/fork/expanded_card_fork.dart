part of '../expanded_card.dart';

const bool _kForkExpandedGestures = true;

extension _ForkExpandedLifecycle on _ExpandedCardState {
  /// Theme reads must wait until initState has completed.
  bool _forkDeferCoverScheme() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _deriveCoverScheme();
    });
    return true;
  }

  void _forkEndDrag(DragEndDetails details) {
    if (forkPlayerDragEnd(context, details)) _dismissExpanded();
  }
}
