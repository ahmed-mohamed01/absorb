import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../main.dart' show rootNavigatorKey;
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../screens/app_shell.dart';
import '../../services/audio_player_service.dart';
import '../../services/ebook_cache.dart';
import '../card_buttons.dart' show showErrorToast;
import '../ebook_router.dart';

// Fork-owned: what a Currently Reading row does when tapped. It carries on
// with the book: the reader for a book being read, the player otherwise.

/// Opens [bookId] where it was left off: the player when it is the player's
/// book, the reader when it is only being read, or loads it into the player.
/// Calls [fallback] (the detail sheet) when the book cannot be fetched.
Future<void> forkContinueBook(
  BuildContext context,
  String bookId, {
  required VoidCallback fallback,
}) async {
  final player = AudioPlayerService();
  if (player.currentItemId == bookId) {
    AppShell.goToAbsorbingGlobal();
    return;
  }
  final api = context.read<AuthProvider>().apiService;
  final lib = context.read<LibraryProvider>();
  if (api == null) return fallback();
  Map<String, dynamic>? item;
  try {
    item = await api.getLibraryItem(bookId);
  } catch (_) {}
  if (!context.mounted) return;
  if (item == null) return fallback();

  final media = item['media'] as Map<String, dynamic>? ?? {};
  final metadata = media['metadata'] as Map<String, dynamic>? ?? {};
  final title = metadata['title'] as String? ?? '';

  // Read when there is no audio, or when only the ebook has been started.
  final audioStarted =
      ((lib.getProgressData(bookId)?['currentTime'] as num?) ?? 0) > 0;
  final readStarted = lib.getEbookProgress(bookId) > 0;
  final ebookFile = resolveEbookFile(item) ?? await cachedEbookFileFor(bookId);
  if (!context.mounted) return;
  if (ebookFile != null &&
      (PlayerSettings.isEbookOnly(item) || (readStarted && !audioStarted))) {
    await openEbookReader(
      context,
      itemId: bookId,
      title: title,
      ebookFile: ebookFile,
    );
    return;
  }
  if (PlayerSettings.isEbookOnly(item)) return fallback();

  // Switch tabs first so the player's auto-expand lands on top.
  AppShell.goToAbsorbingGlobal();
  final error = await player.playItem(
    api: api,
    itemId: bookId,
    title: title,
    author: metadata['authorName'] as String? ?? '',
    coverUrl: lib.getCoverUrl(bookId),
    totalDuration: (media['duration'] as num?)?.toDouble() ?? 0,
    chapters: (media['chapters'] as List<dynamic>?) ?? const [],
    libraryId: item['libraryId'] as String?,
    fromUi: true,
  );
  if (error != null) {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx != null && ctx.mounted) showErrorToast(ctx, error);
  } else {
    unawaited(lib.rememberStartedInAbsorbing(bookId, item));
  }
}
