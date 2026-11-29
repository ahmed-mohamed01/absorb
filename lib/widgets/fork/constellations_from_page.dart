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

Future<void> openConstellationsFromPage(
  BuildContext context, {
  required BookOrbitApiService api,
  required String serverKey,
  required String fileId,
  required bool offline,
  required String? savedCfi,
  required double savedProgress,
  required VoidCallback openReader,
}) async {
  if (_opening) return;
  _opening = true;
  StoryGuide? guide;
  RecapPlace? place;
  // Kept open while the sheet shows, so the refresh after the cached guide
  // lands in the open sheet.
  ValueNotifier<GuideCut>? state;
  final follow = followGuides(
    StoryGuideStore.shared.watch(api, serverKey, fileId),
    (fresh) {
      final shown = state;
      if (shown != null) shown.value = (guide: fresh, cut: shown.value.cut);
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
    guide = results[0] as StoryGuide?;
    final recap = results.length > 1 ? results[1] : null;
    place = recap is RecapFresh ? recapPlace(recap.json) : null;
    if (place == null) {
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
  if (!context.mounted || guide == null)
    unawaited(follow.subscription.cancel());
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
  final cfi = savedCfi ?? '';
  final at =
      place ??
      cfiPlace(cfi, savedProgress) ??
      (
        cut: (s: 0, o: null, placedQuotes: const <String>{}, matches: false),
        cfi: cfi,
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
    ConstellationsOpenRequest.ask(fileId, jumpTo: target);
    openReader();
  }
}
