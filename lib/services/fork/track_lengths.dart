// Fork-owned: reading saved read along file lengths (FORK_NOTES.md).

import 'dart:convert';

/// Saved lengths for a read along of [tracks] files, or null when there are
/// none or they don't fit. A file that couldn't be measured is saved as null
/// and comes back as null, so it isn't measured again on every launch.
List<double?>? forkParseTrackLengths(String? raw, int tracks) {
  if (raw == null) return null;
  try {
    final list = jsonDecode(raw);
    if (list is! List || list.length != tracks) return null;
    return [for (final v in list) v is num && v > 0 ? v.toDouble() : null];
  } catch (_) {
    return null;
  }
}
