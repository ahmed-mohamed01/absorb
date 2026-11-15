# Fork audit, 2026-11-15

Base: upstream `f71a404a` (fork fully synced). Six read-only audits (reader view, reader package, services, screens, widgets, fork-owned code), one behaviour review, Codex for the edits. Detailed per-file audit notes were written to the session scratchpad; this file is the summary and plan.

## Where the fork stands

- 68 upstream files carry fork changes. 153 fork-owned files hold about 50k lines.
- The worst conflict source is upstream code the fork **deleted or rewrote**: every upstream edit there becomes a modify/delete conflict.
- Risk = fork lines in a file x how often upstream edits it. `ebook_reader_view.dart` dwarfs everything (1759 lines x 60 upstream commits in 3 months), then `bookorbit_api_service.dart`, `stats_screen.dart`, `series_books_sheet.dart`, `library_grid_tiles.dart`, `_lp_core.dart`.
- About 360 fork lines were pure re-indentation. 24 edited upstream files have no `// Fork` marker. Several `FORK_NOTES.md` rows were stale.

## Done in this pass (uncommitted)

Same behaviour, smaller merge surface. Method: put deleted upstream code back exactly, bypass it with a one-line flag or early return that calls the fork code.

| | Before | After |
| --- | ---: | ---: |
| Upstream lines deleted/rewritten by the fork | 3008 | 1223 (-59%) |
| All fork-changed lines in upstream files | 6606 | 4724 (-29%) |

| File | Fork +/- before | after | What changed |
| --- | --- | --- | --- |
| `lib/widgets/ebook_reader_view.dart` | 658/1101 | 667/222 | Upstream settings sheet, palettes, font sheet restored; fork versions renamed `_fork*` (`_ForkReaderPalette extends _ReaderPalette`); two one-line delegations. |
| `lib/services/bookorbit_api_service.dart` | 144/452 | 148/59 | Upstream stats bodies restored; three early returns to the fork. |
| `lib/widgets/series_books_sheet.dart` | 116/220 | 44/44 | Auto-scroll, pill row, listener restored; re-indent undone. |
| `lib/screens/absorbing_screen.dart` | 17/158 | 10/3 | Upstream header restored behind `kForkHeaderPill`; fork pill moved to `fork/absorbing_header.dart`. |
| `lib/widgets/home_section.dart` | 61/70 | 40/11 | Snap scroll restored behind `forkFreeScroll`. |
| `absorbing_card.dart`, `expanded_card.dart`, `card_progress_bar.dart` | 63/141 | 91/23 | Button grid, More pill, pill scrubber restored behind `kForkIconBar`/`kForkWavyBar`. |
| `book_card`, `series_card`, `author_card`, `library_grid_tiles` | | | Dropped `cacheManager: CoverCache.instance` (redundant: `useEverywhere()` sets the default). `cacheKey` kept. |
| `api_service.dart` | | | Fork `part` lines moved after upstream's, so new upstream parts don't land inside them. |
| small | | | Dead Watchlist hooks in the picker's dead body, a comment hunk, a stray blank line, a no-op alignment edit: back to upstream. |

Checks: `flutter analyze` 259 issues, same as before (no new errors or warnings). `flutter test`: 549 passed. An independent review compared HEAD and the working tree file by file and found no behaviour difference; the only extra runtime work is a restored `LibraryProvider` listener on the series sheet that marks an already-dirty widget dirty. **Not checked on the emulator.**

## Second pass: fork copies, drift check, enforcement (uncommitted)

| | Start | After pass 1 | After pass 2 |
| --- | ---: | ---: | ---: |
| Upstream lines deleted/rewritten by the fork | 3008 | 1223 | 555 (-82%) |
| All fork-changed lines in upstream files | 6606 | 4724 | 2469 (-63%) |

- **Stats screen**: upstream's file is back to upstream text plus 8 lines. `StatsScreen.createState` returns `ForkStatsScreenState` (`lib/screens/fork/stats_screen_fork.dart`). The session sheet keeps two small generic fixes as hooks.
- **Whole-file fork copies**: `lib/widgets/fork/page_curl.dart` and `lib/services/fork/reader_font_service.dart`; the upstream files are untouched and three import lines point at the copies.
- **Early returns to fork parts**: Library grid tiles, books tab, author sheet (deleted lines 162 to 0), Home, Library screen, series sheet, app shell, expanded card (158 to 77).
- **Drift check** (`scripts/fork/drift.py`) over a 19-row "Copies and bypasses" table in `FORK_NOTES.md`. Tested on real history: it narrowed 9 and 16 upstream commits to the 4 and 2 that touched the replaced code.
- **Enforcement** installed into `.git/fork-hooks` for the clone and all worktrees (`scripts/fork/install-hooks.sh`): FORK_NOTES listing, drift gate on upstream merges (automatic and manual), surface gate (`Fork-Surface:` trailer), and a Claude Code guard against `--no-verify`, `commit -n`, hook rewiring and `--bump-all`. Each gate was tested in a throwaway clone.
- Checks: analyze 256 issues (baseline 259, none new), 549 tests pass, a second independent review found no behaviour change. Not checked on the emulator.

## For discussion (risky or architectural, not done)

Ordered by merge surface saved.

1. **Reader view, the rest** (`ebook_reader_view.dart`, still 667/222). Restore `_loadSettings` and the font injector with one hook each (~75 lines). Keep `_sentenceMode` true during word mode to undo 27 call-site swaps in upstream's busiest area (needs device testing; also fixes RTL arrow keys in word mode, line ~8046). Move ~230 lines of page-turn code into a part file.
2. **`stats_screen.dart`** (446/354). Move restyled helpers into `part 'fork/stats_screen_fork.dart'`, each upstream body kept behind a one-line early return (~500 lines). Also: the fork replaced 8 translated strings with English, a localisation regression for non-English users.
3. **epubView.js** (117/29, upstream churn 21). One fork module loaded after it can wrap `renderTo`, `next`, `previous`, `updateTheme`, `setFontSize` and assign upstream's existing `window.__absorbApplyFontToDoc` hook: ~146 lines to ~6. Also restore `dist/epub.js` and `epub_controller.dart` with prototype wrappers.
4. **Whole-file copies vs hooks** for `page_curl.dart` (540/26) and `reader_font_service.dart` (389/52). A fork copy makes merges free but **stops upstream fixes reaching the fork** unless the drift check below exists. Upstream touched them 1 and 0 times in 3 months, so the copy is cheap now.
5. **Use upstream's progress writes.** Upstream added `_writeFileProgress`/`_clearFileProgress` on 11-12; they duplicate `_forkSaveFileProgress`/`_forkClearFileProgress`. The only gap is `editedAt` (one hook, or an upstream PR). Touches sync, so test carefully.
6. **One routing hook** in `bookorbit_api_service.dart`: Watchlist/Dashboard routing is spread over 6 places in `_dispatch`; one `_forkDispatch` pre-hook replaces them.
7. **pubspec** (24 lines): fonts and the curl shader into a `packages/fork_assets` path package (~2 lines left).
8. **Player route**: restore upstream's `ExpandedCardRoute` and push `ForkPlayerRoute` at the two call sites.
9. **Upstream PRs** that would remove fork code: `absolutePositionStream` memo, account-switch guards in `_lp_core`, an `isVirtualLibraryId` check (removes 6 Watchlist hunks in 5 files), `CachedLineText` `maxLines`/`overflow` (removes 6 two-line deletions), the expanded card's post-frame cover colour (fixes a debug crash), EPUB finish at position 0.

## Reuse upstream instead of reinventing

- Upstream's `formatFileSize` and `formatHm` duplicate two fork byte formatters and two duration formatters.
- The Watchlist service rebuilds LRU/TTL/in-flight caches that `fork/perf_caches.dart` already has.
- Two parsers for the cover-version string; three separate serial chains for settings writes.
- About 12 fork image sites copy the same `CachedNetworkImage` setup; one `ForkNetCover` would do. Most keep the 500 ms fade-in (against the no-pop-in rule) and **pass no `cacheKey`, so they miss covers the grid already cached** (also the book-sheet warm-up, `book_detail_fork.dart:66`).
- Nine sheets draw their own drag handle although `forkSheetHandle` exists.
- `match_compare_view` and `watchlist_release_screen` copy large parts of upstream screens.

## Bugs noticed in passing (not fixed)

- RTL: the shader Curl and Flip page turns ignore `rightToLeft` while input is mirrored (`page_curl.dart`); word mode swaps arrow keys on RTL books, sentence mode does not.
- Activity's remembered state is keyed on the API object, which is rebuilt on every token refresh, so it is probably lost each time (`history_screen.dart:280`).
- Page-turn picture caches never dispose dropped pictures (up to ~5 full-screen bitmaps waiting on GC).
- Every reader font face is base64-written into every chapter iframe; slow for multi-weight uploaded fonts (not measured).
- No tests for the Watchlist merge (1552 lines), the late ebook-progress merge, stats-week cleanup, ABS sync calls, `CoverCache.keyFor`.

## Size smells in fork code

`_buildSettingsSheet` is one 1054-line function (split per tab). `history_screen.dart` is 3103 lines (split into ~4 files). Awards medal painters (~700 lines) belong in their own file. Dead code is small (`ForkWordMode.modePicker`).

## Keeping upstream fixes flowing

Restored-and-bypassed upstream code gets upstream's fixes, but the fork's path does not. Proposal: a "Copies and bypasses" table in `FORK_NOTES.md` (source path, symbol, upstream commit) and a sync-time script listing upstream commits since that commit touching each symbol, so each one is ported or waved off.
