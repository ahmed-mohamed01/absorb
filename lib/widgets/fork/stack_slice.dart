import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';

/// What a stacked-covers tile (a series or a list) shows of [ids]: up to four
/// cover URLs, how many are finished and the mean progress. Selected from
/// [LibraryProvider] so a change elsewhere in the library (a progress sync,
/// a shelf refresh) doesn't rebuild every tile; the covers are joined into
/// one string so the selection compares by value.
(List<String?>, int, double) forkStackSlice(BuildContext context, List<String> ids) {
  final (coverKey, finished, progress) = context.select<LibraryProvider, (String, int, double)>(
    (lib) => forkStackSliceOf(ids, lib.getCoverUrl, lib.getProgressData, lib.getProgress),
  );
  return (
    [for (final u in coverKey.split('\n').take(ids.take(4).length)) u.isEmpty ? null : u],
    finished,
    progress,
  );
}

/// [forkStackSlice]'s selection, apart from the provider.
@visibleForTesting
(String, int, double) forkStackSliceOf(
  List<String> ids,
  String? Function(String id) coverUrl,
  Map<String, dynamic>? Function(String id) progressData,
  double Function(String id) progress,
) {
  double total = 0;
  var done = 0;
  for (final id in ids) {
    if (progressData(id)?['isFinished'] == true) {
      done++;
      total += 1.0;
    } else {
      total += progress(id);
    }
  }
  return (
    ids.take(4).map((id) => coverUrl(id) ?? '').join('\n'),
    done,
    ids.isNotEmpty ? total / ids.length : 0.0,
  );
}
