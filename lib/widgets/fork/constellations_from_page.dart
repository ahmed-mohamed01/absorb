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
  var updated = false;
  var placeRequest = 0;
  final fallback =
      openPlace(
        recap: null,
        savedCfi: savedCfi,
        savedProgress: savedProgress,
      ) ??
      (
        cut: (s: 0, o: null, placedQuotes: const <String>{}, matches: false),
        cfi: savedCfi ?? '',
        progress: savedProgress,
      );
  var at = fallback;
  ValueNotifier<GuideCut>? state;

  Future<void> placeGuide() async {
    if (offline) return;
    final request = ++placeRequest;
    final recap = await api
        .storyRecap(fileId, stop: false)
        .timeout(_cap, onTimeout: () => const RecapUnreachable());
    if (!context.mounted || request != placeRequest) return;
    if (recap is RecapDenied) {
      guide = null;
      state?.value = (guide: _noGuide, cut: fallback.cut);
      return;
    }
    final current = guide;
    if (current != null && recap is RecapFresh) {
      at =
          openPlace(
            recap: recapPlace(recap.json),
            savedCfi: savedCfi,
            savedProgress: savedProgress,
          ) ??
          fallback;
      state?.value = (guide: current, cut: at.cut);
    }
  }

  final follow = followGuides(
    StoryGuideStore.shared.watch(
      api,
      serverKey,
      fileId,
      bookId: int.tryParse(bookId),
      live: true,
      offline: offline,
    ),
    (fresh) {
      final changed = !identical(guide?.sections, fresh?.sections);
      guide = fresh;
      updated = true;
      if (changed) {
        at = fallback;
        placeRequest++;
        if (fresh != null) unawaited(placeGuide());
      }
      state?.value = (guide: fresh ?? _noGuide, cut: at.cut);
    },
  );
  try {
    final first = await follow.first.timeout(_cap, onTimeout: () => null);
    if (!updated) {
      guide = first;
      if (first != null) unawaited(placeGuide());
    }
  } finally {
    _opening = false;
  }
  if (!context.mounted || guide == null) {
    placeRequest++;
    unawaited(follow.subscription.cancel());
  }
  if (!context.mounted) return;
  final cutGuide = guide;
  if (cutGuide == null) {
    showOverlayToast(
      context,
      offline ? _kNotSaved : _kLoadFailed,
      icon: Icons.error_outline_rounded,
    );
    return;
  }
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
  placeRequest++;
  await follow.subscription.cancel();
  shown.dispose();
  final target = picked;
  if (target != null && context.mounted) {
    ConstellationsOpenRequest.ask(fileId, bookId: bookId, jumpTo: target);
    openReader();
  }
}
