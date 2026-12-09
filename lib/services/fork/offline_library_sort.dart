// Fork-owned, pure Dart: how the offline Library tab orders the saved items
// and series (`library_screen_fork.dart`), as the server orders them online.
// See FORK_NOTES.md.

import 'dart:convert';

/// Text order as the server's database gives it (Postgres with a locale
/// collation): case, spaces and punctuation count only to break a tie, so
/// "A Song of Ice and Fire" sorts after "Abhorsen", as it does online.
int forkCompareText(String a, String b) =>
    ForkTextKey(a).compareTo(ForkTextKey(b));

final _notLetterOrDigit = RegExp(r'[^\p{L}\p{N}]', unicode: true);

/// [forkCompareText]'s order, worked out once per text: a sort of thousands
/// compares each title many times.
class ForkTextKey implements Comparable<ForkTextKey> {
  final String letters;
  final String lower;

  factory ForkTextKey(String text) {
    final lower = text.toLowerCase();
    return ForkTextKey._(lower.replaceAll(_notLetterOrDigit, ''), lower);
  }

  const ForkTextKey._(this.letters, this.lower);

  @override
  int compareTo(ForkTextKey other) {
    final c = letters.compareTo(other.letters);
    return c != 0 ? c : lower.compareTo(other.lower);
  }
}

typedef ForkItemNumber = num Function(Map<String, dynamic> item);

/// Text sort keys, read from `media.metadata`.
const forkTextSortKeys = {'title', 'authorNameLF', 'authorName'};

Map<String, dynamic> _meta(Map<String, dynamic> item) {
  final media = item['media'];
  final meta = media is Map ? media['metadata'] : null;
  return meta is Map ? meta.cast<String, dynamic>() : const {};
}

/// A number from the item, its media or its metadata, 0 when missing.
num forkItemNumber(Map<String, dynamic> item, String key) {
  final media = item['media'];
  final v = item[key] ?? (media is Map ? media[key] : null) ?? _meta(item)[key];
  if (v is num) return v;
  return num.tryParse('$v') ?? 0;
}

/// Sorts [items] by [key] (a text key, or a number key read with
/// [forkItemNumber]) or by [number] when given; ties keep newest added first,
/// so equal authors or years don't come out in a random order.
void forkSortItems(
  List<Map<String, dynamic>> items, {
  required String key,
  required bool ascending,
  ForkItemNumber? number,
}) {
  // Each item's sort values once, not on every comparison.
  final text = forkTextSortKeys.contains(key) && number == null;
  final keys = Map<Map<String, dynamic>, Comparable<Object?>>.identity();
  final added = Map<Map<String, dynamic>, num>.identity();
  for (final item in items) {
    keys[item] =
        (number != null
                ? number(item)
                : text
                ? ForkTextKey(_meta(item)[key] as String? ?? '')
                : forkItemNumber(item, key))
            as Comparable<Object?>;
    added[item] = forkItemNumber(item, 'addedAt');
  }

  items.sort((a, b) {
    final c = ascending
        ? keys[a]!.compareTo(keys[b])
        : keys[b]!.compareTo(keys[a]);
    if (c != 0) return c;
    return added[b]!.compareTo(added[a]!);
  });
}

/// Sorts saved series by name (ignoring a leading article when the server
/// sent `nameIgnorePrefix`) or, with [byAdded], by when they were added.
void forkSortSeries(
  List<Map<String, dynamic>> series, {
  required bool byAdded,
  required bool ascending,
}) {
  final names = Map<Map<String, dynamic>, ForkTextKey>.identity();
  for (final s in series) {
    names[s] = ForkTextKey(
      s['nameIgnorePrefix'] as String? ?? s['name'] as String? ?? '',
    );
  }
  num added(Map<String, dynamic> s) => (s['addedAt'] as num?) ?? 0;
  int primary(Map<String, dynamic> a, Map<String, dynamic> b) =>
      byAdded ? added(a).compareTo(added(b)) : names[a]!.compareTo(names[b]!);
  series.sort((a, b) {
    final c = ascending ? primary(a, b) : primary(b, a);
    return c != 0 ? c : names[a]!.compareTo(names[b]!);
  });
}

/// [saved] plus the [extras] (books on the phone) it doesn't hold: a book
/// added and downloaded after the library was last saved still shows
/// offline.
List<Map<String, dynamic>> forkWithMissing(
  List<Map<String, dynamic>> saved,
  Iterable<Map<String, dynamic>> extras,
) {
  final ids = {for (final r in saved) r['id']};
  return [
    ...saved,
    for (final e in extras)
      if (e['id'] is String && ids.add(e['id'])) e,
  ];
}

/// One download or kept ebook as the offline Library lists it: what
/// [onPhone] holds per book (`id`, `session` JSON, `title`, `author`).
/// The item the download kept, passed through [strip], when the session
/// holds it, else the title and author as upstream's offline list builds
/// them. Runs off the UI thread: sessions carry tracks and chapters.
List<Map<String, dynamic>> forkOnPhoneEntries(
  List<Map<String, String?>> onPhone,
  dynamic Function(dynamic) strip,
) {
  Map<String, dynamic> entry(Map<String, String?> d) {
    num duration = 0;
    try {
      final session = jsonDecode(d['session'] ?? '{}');
      final li = session is Map ? session['libraryItem'] : null;
      if (li is Map && li['id'] == d['id']) {
        return (strip(li) as Map).cast<String, dynamic>();
      }
      // Kept so an audiobook isn't taken for an ebook ("hide ebook-only").
      if (session is Map && session['duration'] is num) {
        duration = session['duration'] as num;
      }
    } catch (_) {}
    return {
      'id': d['id'],
      'media': {
        'metadata': {
          'title': d['title'] ?? '',
          'authorName': d['author'] ?? '',
        },
        'duration': duration,
      },
    };
  }

  return [for (final d in onPhone) entry(d)];
}
