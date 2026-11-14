import 'dart:io';

import 'package:flutter/foundation.dart';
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
  try {
    final line = (await File('/proc/meminfo').readAsLines())
        .firstWhere((l) => l.startsWith('MemTotal:'));
    final kb = int.parse(RegExp(r'\d+').firstMatch(line)!.group(0)!);
    final totalGb = kb / (1024 * 1024);
    final mb = totalGb >= 11
        ? 400
        : totalGb >= 7
            ? 250
            : totalGb >= 5
                ? 150
                : 0;
    if (mb == 0) return;
    // The count grows with the bytes, or small grid decodes hit the default
    // 1000-image cap long before the bytes run out.
    PaintingBinding.instance.imageCache
      ..maximumSizeBytes = mb << 20
      ..maximumSize = mb >= 400 ? 3000 : mb >= 250 ? 2000 : 1000;
    debugPrint('[CoverMemory] ${totalGb.toStringAsFixed(1)} GB RAM, '
        'image cache $mb MB');
  } catch (e) {
    debugPrint('[CoverMemory] keeping the default image cache: $e');
  }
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
