import 'story_guide_model.dart';

Iterable<GuideAnchor> _lineAnchors(List<GuideLine> lines) =>
    lines.map((line) => line.through);

/// A Plus card's anchors, so the reader's quote fallback places its facts
/// as it places everything else.
Iterable<GuideAnchor> _cardAnchors(GuideCard? card) sync* {
  if (card == null) return;
  for (final section in card.sections) {
    for (final fact in section.facts) {
      yield fact.from;
      if (fact.until case final until?) yield until;
    }
    for (final version in section.versions) {
      yield version.through;
      if (version.until case final until?) yield until;
    }
  }
  for (final stage in card.stages) {
    yield stage.from;
  }
  yield* card.appearanceUnits;
}

Iterable<GuideAnchor> guideAnchors(StoryGuide guide) sync* {
  for (final event in guide.events) {
    yield event.through;
  }
  for (final strand in guide.strands) {
    if (strand.labelFrom case final from?) yield from;
  }
  for (final entity in guide.entities) {
    yield* _cardAnchors(entity.card);
    yield* entity.names.map((name) => name.at);
    yield* _lineAnchors(entity.lines);
    yield* _lineAnchors(entity.profiles);
    for (final join in entity.joins) {
      yield* join.names.map((name) => name.at);
      yield join.at;
      yield* _cardAnchors(join.card);
      yield* _lineAnchors(join.lines);
      yield* _lineAnchors(join.profiles);
    }
  }
  for (final tie in guide.ties) {
    yield tie.at;
    yield* tie.quotes;
    if (tie.until case final until?) yield until;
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
