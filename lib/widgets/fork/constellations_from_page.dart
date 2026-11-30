// Fork-owned: the Reading Guide card's Open guide. Shows the reader's own
// Constellations sheet over the book page, cut at the saved ebook position,
// so no reader opens first. The cut comes from the story recap reply, else
// from the saved CFI's chapter (offline, or a server that predates the cut),
// else the book's start. A passage picked there opens the reader, which
// jumps to it. With no guide to show it says so and stays on the page.
// See FORK_NOTES.md.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../services/fork/constellations_open_request.dart';
import '../../services/fork/recap_cut.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import '../../services/fork/story_guide_store.dart';
import '../overlay_toast.dart';
import 'constellations_jump.dart';
import 'constellations_sheet.dart';

// New text stays plain until upstream takes it (FORK_NOTES rule 4).
const _kLoadFailed = "Couldn't load the Reading Guide.";
const _kNotSaved =
    "The Reading Guide isn't saved on this device yet. Connect to load it.";

// Both reads are small; past this the page says it couldn't load.
const _cap = Duration(seconds: 8);

var _opening = false;

final _noGuide = StoryGuide.fromJson(const {});

Future<void> openConstellationsFromPage(
  BuildContext context, {
  required BookOrbitApiService api,
  required String serverKey,
  required String fileId,
  required String bookId,
  required bool offline,
  required String? savedCfi,
  required double savedProgress,
  required VoidCallback openReader,
}) async {
  if (_opening) return;
  _opening = true;
  StoryGuide? guide;
  RecapPlace? recapAt;
  var denied = false;
  var updated = false;
  // Kept open while the sheet shows, so the refresh after the cached guide
  // lands in the open sheet. The newest guide is kept while the recap still
  // loads, so a refresh landing then is not lost.
  ValueNotifier<GuideCut>? state;
  final follow = followGuides(
    StoryGuideStore.shared.watch(api, serverKey, fileId),
    (fresh) {
      guide = fresh;
      updated = true;
      final shown = state;
      // A guide the server says is gone empties the open sheet, as the
      // reader's does.
      if (shown != null) {
        shown.value = (guide: fresh ?? _noGuide, cut: shown.value.cut);
      }
    },
  );
  try {
    final results = await Future.wait<Object?>([
      follow.first.timeout(_cap, onTimeout: () => null),
      if (!offline)
        api
            .storyRecap(fileId, stop: false)
            .timeout(_cap, onTimeout: () => const RecapUnreachable()),
    ]);
    // A refresh (or removal) that already landed is newer than the first.
    if (!updated) guide = results[0] as StoryGuide?;
    final recap = results.length > 1 ? results[1] : null;
    // 403 or 404: this user can no longer read the file.
    denied = recap is RecapDenied;
    recapAt = recap is RecapFresh ? recapPlace(recap.json) : null;
    if (recapAt == null) {
      debugPrint(
        '[Constellations] book page: no placed recap '
        '(${recap.runtimeType}), cutting at the saved chapter',
      );
    }
  } catch (e) {
    debugPrint('[Constellations] book page open failed: $e');
  } finally {
    _opening = false;
  }
  if (denied) guide = null;
  if (!context.mounted || guide == null) {
    unawaited(follow.subscription.cancel());
  }
  if (!context.mounted) return;
  final cutGuide = guide;
  if (cutGuide == null) {
    debugPrint('[Constellations] book page: no guide (offline: $offline)');
    showOverlayToast(
      context,
      offline ? _kNotSaved : _kLoadFailed,
      icon: Icons.error_outline_rounded,
    );
    return;
  }
  final at =
      openPlace(
        recap: recapAt,
        savedCfi: savedCfi,
        savedProgress: savedProgress,
      ) ??
      (
        cut: (s: 0, o: null, placedQuotes: const <String>{}, matches: false),
        cfi: savedCfi ?? '',
        progress: savedProgress,
      );

  final shown = state = ValueNotifier<GuideCut>((guide: cutGuide, cut: at.cut));
  GuideAnchor? picked;
  await showConstellationsSheet(
    context,
    state: shown,
    progress: at.progress,
    onAskJump: (askContext, target) async {
      final now = shown.value.guide;
      final copy = constellationsJumpCopy(
        now,
        target,
        from: constellationsOrigin(
          now,
          cfi: at.cfi,
          s: at.cut.s,
          progress: at.progress,
        ),
      );
      final go = await confirmJump(
        askContext,
        title: copy.title,
        quote: copy.quote,
        from: copy.from,
      );
      if (go) picked = target;
      return go;
    },
  );
  state = null;
  await follow.subscription.cancel();
  shown.dispose();
  final target = picked;
  if (target != null && context.mounted) {
    ConstellationsOpenRequest.ask(fileId, bookId: bookId, jumpTo: target);
    openReader();
  }
}
