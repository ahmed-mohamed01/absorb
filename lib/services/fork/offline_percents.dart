// Fork-owned, pure Dart: the percents BookOrbit gives without a position,
// kept on the phone for an offline start. BookOrbit lists a book read as an
// ebook only (and any book it has no place for) by its plain reading percent
// (`BookOrbitMapper.cardProgress`, `positionUnknown`), with no ebook
// percent, so upstream's saved ebook places (`ebook_spots`) leave it out
// and offline it showed 0%. Used only when the server can't be reached at
// startup; online the server's list is the truth. See FORK_NOTES.md.

/// Marks an entry put back from the phone rather than sent by the server.
const forkOverlaidKey = 'forkOverlaid';

/// What to keep of [progressMap]: per book, the plain percent and finished
/// flag of every entry the server gave no position for, when there is
/// something to show.
Map<String, Map<String, dynamic>> forkPlainPercents(
  Map<String, Map<String, dynamic>> progressMap,
) => {
  for (final e in progressMap.entries)
    if (e.value['positionUnknown'] == true &&
        e.value[forkOverlaidKey] != true &&
        (e.value['isFinished'] == true ||
            ((e.value['progress'] as num?) ?? 0) > 0))
      e.key: {
        'p': ((e.value['progress'] as num?) ?? 0).toDouble(),
        'f': e.value['isFinished'] == true,
      },
};

/// Whether [progressMap] still holds a percent put back from the phone at
/// an offline start. `forkPlainPercents` leaves those out, so saving before
/// the server's progress replaces them would write the file nearly empty.
bool forkHasOverlaid(Map<String, Map<String, dynamic>> progressMap) =>
    progressMap.values.any((v) => v[forkOverlaidKey] == true);

/// Whether saving the ebook places now could write them over with less
/// than was saved: a BookOrbit account whose map holds neither the saved
/// copy nor the server's list this account load. BookOrbit's signed-in user
/// carries an empty progress list, so at an online start the map holds only
/// what the phone put in (a queued offline place, a page just read) until
/// the progress fetch lands.
/// [savedCopyLoaded]: an offline start put the saved places back, so the
/// map holds what was saved. [serverListApplied]: the provider put the
/// server's progress list into the map this account load.
/// Once either arrived, an empty map is real (the only book reset) and its
/// save must go through, or the old place comes back on the next offline
/// start. Audiobookshelf is never held.
bool forkHoldSpotsSave({
  required bool bookOrbit,
  required bool savedCopyLoaded,
  required bool serverListApplied,
}) => bookOrbit && !savedCopyLoaded && !serverListApplied;

/// Reading on the phone replaces a percent put back from disk: `getProgress`
/// reads `progress` before `ebookProgress`, so a restored 40% left in the
/// entry hid the 60% just read. Server entries are left alone.
void forkDropOverlaid(Map<String, dynamic> mp) {
  if (mp[forkOverlaidKey] != true) return;
  // isFinished stays: it is upstream's to change when reading goes on.
  mp
    ..remove('progress')
    ..remove('currentTime')
    ..remove('positionUnknown')
    ..remove(forkOverlaidKey);
}

/// Puts the [saved] percents into [progressMap] for books the phone knows
/// nothing of: no percent, finished flag or ebook place (a place read on
/// the phone, saved or queued, is newer than the server's last percent).
/// Books in [reset] stay reset, and books in [skip] (an ebook place queued
/// offline, put in after this) are left to that place. True when anything
/// was added.
bool forkOverlayPlainPercents(
  Map<String, Map<String, dynamic>> progressMap,
  Map<String, dynamic> saved,
  Set<String> reset, {
  Set<String> skip = const {},
}) {
  var changed = false;
  for (final e in saved.entries) {
    final v = e.value;
    if (v is! Map || reset.contains(e.key) || skip.contains(e.key)) continue;
    final p = v['p'];
    if (p is! num) continue;
    final current = progressMap[e.key];
    if (current != null &&
        (current.containsKey('progress') ||
            current.containsKey('isFinished') ||
            current['ebookLocation'] != null ||
            ((current['ebookProgress'] as num?) ?? 0) > 0)) {
      continue;
    }
    progressMap[e.key] = {
      ...?current,
      'libraryItemId': e.key,
      'progress': p.toDouble().clamp(0.0, 1.0),
      'currentTime': 0,
      'isFinished': v['f'] == true,
      'positionUnknown': true,
      // Not the server's: never saved again as if it were.
      forkOverlaidKey: true,
    };
    changed = true;
  }
  return changed;
}

/// A book's saved percents, shown at an online start until the server's
/// list is in: [plain] from `fork_plain_percents`, [ebook] from upstream's
/// `ebook_spots`.
typedef ForkProvisionalPercent = ({double plain, double ebook});

/// The saved percents per book, read from the two saved files' decoded
/// JSON ([spots]: `ebook_spots`, [plain]: `fork_plain_percents`). Anything
/// unreadable is left out; books with nothing above 0 too.
Map<String, ForkProvisionalPercent> forkProvisionalTable(
  Object? spots,
  Object? plain,
) {
  double pct(Object? v) => v is num ? v.toDouble().clamp(0.0, 1.0) : 0.0;
  final ebook = <String, double>{
    if (spots is Map)
      for (final e in spots.entries)
        if (e.key is String && e.value is Map)
          e.key as String: pct((e.value as Map)['prog']),
  };
  final plainPct = <String, double>{
    if (plain is Map)
      for (final e in plain.entries)
        if (e.key is String && e.value is Map)
          e.key as String: pct((e.value as Map)['p']),
  };
  return {
    for (final id in {...ebook.keys, ...plainPct.keys})
      if ((plainPct[id] ?? 0) > 0 || (ebook[id] ?? 0) > 0)
        id: (plain: plainPct[id] ?? 0, ebook: ebook[id] ?? 0),
  };
}

/// The saved percent to show for [itemId] while the progress map has no
/// entry for it: only before this account load's map was filled
/// ([applied]: the server's list, or the saved copy at an offline start, is
/// in) and never for a book in [reset]. Display only: it is never put into
/// the map, where `_refreshProgress` would take a saved ebook place for an
/// unsent one and send it over a newer server place. [ebook] asks for the
/// ebook's own percent (`getEbookProgress`); otherwise the plain percent,
/// else the ebook's, as `getProgress` reads an entry. Null when none.
double? forkProvisionalPercent(
  Map<String, ForkProvisionalPercent>? table,
  String itemId, {
  required Set<String> reset,
  required bool applied,
  bool ebook = false,
}) {
  if (table == null || applied || reset.contains(itemId)) return null;
  final saved = table[itemId];
  if (saved == null) return null;
  if (ebook) return saved.ebook > 0 ? saved.ebook : null;
  final p = saved.plain > 0 ? saved.plain : saved.ebook;
  return p > 0 ? p : null;
}
