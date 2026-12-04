import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Sizes Flutter's decoded-image cache to the phone.
///
/// The default 100 MB holds about 190 grid covers at a 3-column phone's decode
/// size, so a Library scroll pushed covers out as fast as it brought them in.
/// A cover that isn't decoded in memory waits for a fast fling to slow down
/// before it loads, which is why grids scrolled past blank tiles. Phones with
/// room for more keep more; small phones stay at the default, where dense
/// grids have run out of memory before. Android only: iOS reclaims memory from
/// large apps far sooner.
Future<void> sizeImageCacheForDevice() async {
  if (kIsWeb || !Platform.isAndroid) return;
  freeDroppedImagesOnMemoryPressure();
  try {
    final line = (await File('/proc/meminfo').readAsLines())
        .firstWhere((l) => l.startsWith('MemTotal:'));
    final kb = int.parse(RegExp(r'\d+').firstMatch(line)!.group(0)!);
    final totalGb = kb / (1024 * 1024);
    final mb = coverCacheMbFor(totalGb);
    if (mb == 0) return;
    // The count grows with the bytes, or small grid decodes hit the default
    // 1000-image cap long before the bytes run out.
    PaintingBinding.instance.imageCache
      ..maximumSizeBytes = mb << 20
      ..maximumSize = mb >= 200 ? 2000 : 1000;
    debugPrint('[CoverMemory] ${totalGb.toStringAsFixed(1)} GB RAM, '
        'image cache $mb MB');
  } catch (e) {
    debugPrint('[CoverMemory] keeping the default image cache: $e');
  }
}

/// The image cache size in MB for a phone with [totalGb] of RAM, or 0 to keep
/// Flutter's default 100 MB.
///
/// A full cache measured about three times its nominal size in GPU memory, so
/// the 400 MB this once gave large phones held over 1 GB and left the rest of
/// the phone short. 200 MB scrolled just as smoothly in the same test.
int coverCacheMbFor(double totalGb) => totalGb >= 7
    ? 200
    : totalGb >= 5
        ? 150
        : 0;

/// Frees the images Flutter drops when Android asks for memory, which it also
/// does each time the app leaves the screen.
///
/// Flutter empties the image cache straight away but frees each image in a
/// post-frame callback, and no frame is drawn in the background. A full cache
/// stayed allocated the whole time the app was hidden and went only when it
/// came back. A forced frame runs those callbacks; nothing is put on screen.
void freeDroppedImagesOnMemoryPressure() {
  WidgetsBinding.instance
    ..removeObserver(_droppedImageRelease)
    ..addObserver(_droppedImageRelease);
}

final _droppedImageRelease = _DroppedImageRelease();

class _DroppedImageRelease with WidgetsBindingObserver {
  @override
  void didHaveMemoryPressure() =>
      SchedulerBinding.instance.scheduleForcedFrame();
}

/// Scroll physics for cover grids that load covers during a fling.
///
/// Flutter holds back any image that isn't decoded yet while a list moves
/// faster than about a screen height a second, and starts it once the fling
/// slows, so a fast scroll showed placeholders that filled in at the end.
/// Decoding runs off the UI thread and grid covers are decoded small, so
/// loading them straight away is what native apps do too.
class EagerImageScrollPhysics extends ScrollPhysics {
  const EagerImageScrollPhysics({super.parent});

  @override
  EagerImageScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      EagerImageScrollPhysics(parent: buildParent(ancestor));

  @override
  bool recommendDeferredLoading(
          double velocity, ScrollMetrics metrics, BuildContext context) =>
      false;
}

/// The Library grids' physics: always scrollable, covers load mid-fling.
const coverGridScrollPhysics =
    EagerImageScrollPhysics(parent: AlwaysScrollableScrollPhysics());
