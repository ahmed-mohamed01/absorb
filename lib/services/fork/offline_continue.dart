// Fork-owned, pure Dart: the offline Home's Continue shelves when they come
// from the saved snapshot (`providers/fork/library_snapshot.dart`). The saved
// shelves are the server's as last fetched, but offline, play happens on the
// phone. See FORK_NOTES.md.

/// Book shelves whose entries are books in progress.
const forkContinueShelves = {'continue-listening', 'continue-reading'};

/// [sections] with books [finished] since dropped from every Continue shelf
/// (a shelf left empty goes), and downloaded books started since and on no
/// Continue shelf put first in Continue Listening, as upstream's offline
/// Home does. [progress] is the audio progress, 0 to 1. Podcast Homes are
/// returned as they are: shows are keyed apart from their episodes.
List<dynamic> forkOfflineContinue(
  List<dynamic> sections, {
  required bool Function(String id) finished,
  required double Function(String id) progress,
}) {
  Map? downloads;
  for (final s in sections) {
    if (s is Map && s['id'] == 'downloaded-books') downloads = s;
  }
  if (downloads?['type'] == 'podcast') return sections;

  bool done(dynamic e) => e is Map && e['id'] is String && finished(e['id']);
  final onShelf = <dynamic>{};
  var changed = false;
  final out = <dynamic>[];
  for (final s in sections) {
    if (s is Map && forkContinueShelves.contains(s['id'])) {
      final entities = s['entities'] as List? ?? const [];
      final kept = [
        for (final e in entities)
          if (!done(e)) e,
      ];
      for (final e in kept) {
        if (e is Map) onShelf.add(e['id']);
      }
      if (kept.length != entities.length) {
        changed = true;
        if (kept.isNotEmpty) {
          out.add(<String, dynamic>{
            ...s.cast<String, dynamic>(),
            'entities': kept,
          });
        }
        continue;
      }
    }
    out.add(s);
  }

  final started = [
    for (final e in downloads?['entities'] as List? ?? const [])
      if (e is Map &&
          e['id'] is String &&
          !onShelf.contains(e['id']) &&
          progress(e['id']) > 0 &&
          !done(e))
        e,
  ];
  if (started.isEmpty) return changed ? out : sections;

  final i = out.indexWhere((s) => s is Map && s['id'] == 'continue-listening');
  if (i < 0) {
    return [
      <String, dynamic>{
        'id': 'continue-listening',
        'label': 'Continue Listening',
        'type': 'book',
        'entities': started,
      },
      ...out,
    ];
  }
  final shelf = out[i] as Map;
  out[i] = <String, dynamic>{
    ...shelf.cast<String, dynamic>(),
    'entities': [...started, ...(shelf['entities'] as List? ?? const [])],
  };
  return out;
}
