import 'story_guide_model.dart';

Iterable<GuideAnchor> _lineAnchors(List<GuideLine> lines) =>
    lines.map((line) => line.through);

Iterable<GuideAnchor> guideAnchors(StoryGuide guide) sync* {
  for (final entity in guide.entities) {
    yield* entity.names.map((name) => name.at);
    yield* _lineAnchors(entity.lines);
    yield* _lineAnchors(entity.profiles);
    for (final join in entity.joins) {
      yield* join.names.map((name) => name.at);
      yield join.at;
      yield* _lineAnchors(join.lines);
      yield* _lineAnchors(join.profiles);
    }
  }
  for (final tie in guide.ties) {
    yield tie.at;
    yield* tie.quotes;
  }
  for (final link in guide.links) {
    yield link.at;
    if (link.until case final until?) yield until;
  }
  yield* _lineAnchors(guide.summaries);

  final chronicle = guide.chronicle;
  if (chronicle == null) return;
  yield* chronicle.joins.values;
  if (chronicle.covers case final covers?) yield covers;
  for (final lines in chronicle.pairs.values) {
    yield* _lineAnchors(lines);
  }
  for (final entity in chronicle.entities.values) {
    yield* _lineAnchors(entity.about);
    yield* _lineAnchors(entity.now);
    for (final entry in entity.timeline) {
      yield entry.at;
      yield entry.through;
    }
    for (final snapshot in entity.abilities) {
      yield snapshot.through;
      for (final item in snapshot.items) {
        yield item.since;
      }
    }
  }
}
