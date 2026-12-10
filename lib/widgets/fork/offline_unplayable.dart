import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import '../../services/download_service.dart';
import '../../services/ebook_cache.dart';
import '../../services/fork/fork_settings.dart';

// Fork-owned: offline, a book that is not on the phone (no download, no kept
// ebook) is shown dimmed rather than hidden, so the saved library can be
// browsed but it is clear what can't be played. Podcasts are left alone: a
// show's downloads are its episodes, keyed apart. See FORK_NOTES.md.

/// Whether [itemId] can be opened with no server: downloaded audio, or a
/// kept ebook.
bool forkPlayableOffline(String itemId) {
  final dl = DownloadService();
  return dl.isDownloaded(itemId) || dl.keptEbook(itemId) != null;
}

/// Whether [itemId]'s ebook can be opened with no server: kept by the
/// reader, or downloaded as an ebook-only book (a download with no audio
/// files). The reader's own cache is checked apart (`cachedEbookFileFor`).
bool forkEbookOnPhone(String itemId) {
  final dl = DownloadService();
  return dl.keptEbook(itemId) != null ||
      (dl.isDownloaded(itemId) && dl.getInfo(itemId).localPaths.isEmpty);
}

/// Whether Cache Library for offline viewing is on for the signed-in
/// account (for the book sheet, a part file that can't import it).
bool get forkCacheLibraryOfflineOn => ForkSettings.cacheLibraryOffline;

/// Whether the reader's cache holds a non-empty file for [itemId], as
/// `cachedEbookFileFor` would find it, by asking for its few possible names
/// rather than listing the folder.
Future<bool> forkEbookInReaderCache(String itemId) async {
  try {
    final base = await getApplicationSupportDirectory();
    for (final ext in allEbookFormats) {
      final stat = await File('${base.path}/ebook_cache/$itemId.$ext').stat();
      if (stat.type == FileSystemEntityType.file && stat.size > 0) return true;
    }
  } catch (_) {}
  return false;
}

const _kUnavailableOffline = 'Not downloaded, unavailable offline';

class ForkOfflineUnplayable extends StatelessWidget {
  final String? itemId;
  final Widget child;

  const ForkOfflineUnplayable({
    super.key,
    required this.itemId,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // Only where the saved library is shown offline (BookOrbit, phones);
    // elsewhere offline lists hold downloads alone, as upstream.
    final watch = context.select<LibraryProvider, bool>(
      (l) =>
          l.isOffline &&
          l.forkSnapshotOn &&
          !(l.isPodcastLibrary && !l.homeDashboard),
    );
    final id = itemId;
    // The same tree either way, so an offline flip doesn't rebuild the
    // card's state (its cover) from scratch. A veil in the page colour, not
    // Opacity: no extra layer per tile.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        if (watch && id != null && id.isNotEmpty)
          Positioned.fill(
            // A download removed (or a kept ebook added) while offline
            // changes the veil without a reload. Listens offline only:
            // online, download progress would rebuild every tile.
            child: ListenableBuilder(
              listenable: DownloadService(),
              builder: (context, _) => forkPlayableOffline(id)
                  ? const SizedBox.shrink()
                  : IgnorePointer(
                      child: Semantics(
                        label: _kUnavailableOffline,
                        child: ColoredBox(
                          color: Theme.of(
                            context,
                          ).scaffoldBackgroundColor.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
            ),
          ),
      ],
    );
  }
}
