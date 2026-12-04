import 'package:absorb/services/fork/cover_memory.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the cover cache follows the phone RAM and tops out at 200 MB', () {
    expect(coverCacheMbFor(15.2), 200);
    expect(coverCacheMbFor(7.4), 200);
    expect(coverCacheMbFor(5.6), 150);
    expect(coverCacheMbFor(3.7), 0, reason: 'small phones keep the default');
  });

  testWidgets('images dropped on memory pressure are freed while hidden', (
    tester,
  ) async {
    freeDroppedImagesOnMemoryPressure();
    final image = (await tester.runAsync(
      () => createTestImage(width: 2, height: 2),
    ))!;
    imageCache.putIfAbsent(
      'cover',
      () => OneFrameImageStreamCompleter(
        SynchronousFuture(ImageInfo(image: image)),
      ),
    );
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    expect(tester.binding.hasScheduledFrame, isFalse);

    // Android sends this when the app leaves the screen.
    tester.binding.handleMemoryPressure();
    expect(imageCache.containsKey('cover'), isFalse);
    expect(
      image.debugDisposed,
      isFalse,
      reason: 'Flutter frees a dropped image after the next frame',
    );
    expect(
      tester.binding.hasScheduledFrame,
      isTrue,
      reason: 'no frame is drawn in the background unless one is forced',
    );

    await tester.pump();
    expect(image.debugDisposed, isTrue);
  });
}
