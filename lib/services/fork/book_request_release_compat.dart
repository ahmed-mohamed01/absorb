part of '../book_requests.dart';

const forkAbridgedReleaseLabel = 'Abridged';

extension ForkBookRequestRelease on BookRequestRelease {
  int? get grabs => (raw['grabs'] as num?)?.toInt();

  bool get abridged =>
      raw['abridged'] == true || reasons.any((r) => r.code == 'abridged');
}

List<BookRequestRelease> _forkSortBestReleases(
  List<BookRequestRelease> releases,
  int Function(int?, int?) byTier,
) {
  final ranked = releases.indexed.toList();
  ranked.sort((a, b) {
    final tier = byTier(a.$2.tier, b.$2.tier);
    if (tier != 0) return tier;
    final score = b.$2.score.compareTo(a.$2.score);
    if (score != 0) return score;
    final seeders = (b.$2.seeders ?? -1).compareTo(a.$2.seeders ?? -1);
    if (seeders != 0) return seeders;
    final grabs = (b.$2.grabs ?? -1).compareTo(a.$2.grabs ?? -1);
    return grabs != 0 ? grabs : a.$1.compareTo(b.$1);
  });
  return [for (final (_, release) in ranked) release];
}
