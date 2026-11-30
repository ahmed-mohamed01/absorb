import 'dart:async';

import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/services/fork/story_guide_store.dart';
import 'package:flutter_test/flutter_test.dart';

StoryGuide _guide(String name) => StoryGuide.fromJson({
  'entities': [
    {'key': name, 'name': name, 'kind': 'character'},
  ],
});

void main() {
  test('the cached guide opens and the refresh still arrives', () async {
    final guides = StreamController<StoryGuide?>();
    final later = <StoryGuide?>[];
    final follow = followGuides(guides.stream, later.add);

    final kept = _guide('kept');
    guides.add(kept);
    expect(await follow.first, same(kept));

    final fresh = _guide('fresh');
    guides.add(fresh);
    await Future<void>.delayed(Duration.zero);
    expect(later, [same(fresh)]);

    await follow.subscription.cancel();
    expect(guides.hasListener, isFalse);
  });

  test('a removal after the first guide reaches the update', () async {
    final guides = StreamController<StoryGuide?>();
    final later = <StoryGuide?>[];
    final follow = followGuides(guides.stream, later.add);
    guides.add(_guide('kept'));
    await follow.first;
    guides.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(later, [isNull]);
    await follow.subscription.cancel();
  });

  test('a stream that ends with nothing opens nothing', () async {
    final follow = followGuides(const Stream<StoryGuide?>.empty(), (_) {});
    expect(await follow.first, isNull);
  });

  test('the store is shared with the reader', () {
    expect(identical(StoryGuideStore.shared, StoryGuideStore.shared), isTrue);
  });
}
