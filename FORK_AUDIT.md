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

## Third pass: quality and resilience review (2026-11-15, fork at f3a31477)

Four read-only reviews (reader, data layer, fork UI, hooks in upstream files). Upstream has no commits past f71a404a. Items marked (checked) were re-read by hand; the rest were verified by the reviewer against the code.

### Bugs and resilience (fix first)

1. (checked) **Ebook and narration position saves lost upstream's fallback.** `_forkSaveFileProgress`/`_forkClearFileProgress` (`fork/bookorbit_open_routes.dart:38`) treat an unreadable `/app-info` as "has reading-progress" and never fall back on a 404; upstream's `_writeFileProgress` does and remembers it (`_oldProgressRoute`). An older server or a failed `/app-info` makes every save throw, and each save first waits up to 10 s re-asking `/app-info` (failures aren't cached). `int.parse(fileId)` can throw too. Fix: use upstream's pair with an optional `editedAt` (one hook), delete the fork pair.
2. (checked) **Request joining is shared across accounts.** `_forkInFlight` (`fork/bookorbit_perf.dart:57`) is keyed by URL only and `_forkPerfClearCaches` never clears it. Switching accounts on one server mid-request can hand the new account the old one's detail, progress or `/auth/me`, then cache it (10 min for permissions). Fix: `InFlightJoin.clear()` called from `_forkPerfClearCaches`, or the cache generation in the key.
3. **Watchlist vanishes on a network blip.** `_watchSummary` (`fork/bookorbit_watchlist.dart:268`) overwrites the last good summary with null on any error, so the library list drops the Watchlist for 30 s and `LibraryCache` saves that. Fix: keep the old summary on non-404 errors.
4. **Theme sync skips the new account.** `ForkThemeSync.pull` (`fork/theme/theme_store.dart:585`) returns while the previous account's read is busy; that read then exits as stale. The new theme loads only on next resume. Fix: re-pull after `finally` when the account changed.
5. **Health pings go to the old server.** `connection_warmer.dart` never clears `_apiRoot`; after sign-out or a switch to Audiobookshelf every touch after 2.5 s idle sends 3 `GET /health` to the old BookOrbit server. Fix: clear it on cache clears.
6. **A saved session can be reported as failed.** Add/edit/delete session await `_forgetListeningStats` (prefs and platform channel) inside the try that reports the server write (`bookorbit_api_service.dart` ~5150). A local failure invites a retry and a duplicate. Fix: run the fork stats refresh in its own try or unawaited.
7. **Edit metadata blanks after a save.** `_save` reloads; a failed reload sets `_loadError` and swaps the form for the error view (`fork/edit_metadata_page.dart:372`). Fix: set `_loadError` only when nothing loaded yet.
8. **Release refresh wipes the list.** Refresh in `fork/watchlist_release_screen.dart:84` swaps results for a spinner and a failure shows only Retry. Fix: keep the list, show progress in the header, toast the failure.
9. **Speed pill can show the previous book's speed** (`fork/player_icon_bar.dart:384`): a slower earlier load lands last. Fix: drop results for an item no longer shown.
10. **Reader:** the curl shot timer re-arms after dispose (`fork/ebook_reader_turns.dart:419`, no mounted check) and so can `_armSentenceAuto` in the wpm stepper's `.then`; image codecs are never disposed (`ebook_reader_turns.dart:163`, `:659`); the font picker's accessibility remove action has no catch (`fork/reader_font_picker.dart:~178`); `fontFaceCss` (`fork/reader_font_service.dart:454`) re-reads and base64-encodes every face file on the UI thread on each viewer mount, settings close and picker row (MBs for a 4-face woff2 family). Fix: mounted guards, `codec.dispose()`, one catching helper, cache the CSS per font id built in `compute`.

### Performance

- Library list at start awaits `/auth/me`, libraries and `/monitored` one after another (`_forkDispatch`, up to 8 s more when `/monitored` hangs): `Future.wait`.
- `_forkFinishAlreadyHeld` makes 3 serial GETs per finished push; `positionSyncProgress` 2; `_watchRefreshRequestWork` re-reads authors one by one: run them together.
- History: `_daySeconds` rebuilds the whole day map several times per build (`fork/history_screen.dart:621`); Awards re-sorts every tier per build (`fork/awards_view.dart:274`); the book sheet re-parses the description HTML with 13 regexes plus a text layout per rebuild (`fork/book_detail_redesign.dart:1167`). Memoize per input.

### Less fork code

- Copies that barely differ from upstream, back to hooks: `library_books_tab_fork.dart` (~270 lines for ~9 hooks), `_ForkGridAuthorTile` (~175 lines for ~6 hooks), three author-sheet builders (~110 lines for 3 hooks), `_forkTurnUnderCover` and `_forkNarrationMovesSpots` (checked: identical to upstream), `_forkRestoreHighlights` (one added call), `_forkShowSettingsTab`/`_forkSettingsTabSwitcher` (verbatim copies), `_forkEstimateOffsetFor` (1 line differs).
- Shared fork widgets: one `ForkSegmented<T>` for 4 hand-drawn segmented controls (~130 lines, also fixes style drift), one `ForkSmallCover` for 4 stats/activity covers (~50), one `ForkLoadFailed` for 4 retry blocks (~40).
- Watchlist caches re-implement `BoundedMap`/`InFlightJoin` (`perf_caches.dart` needs `values` and `clear()`); `/auth/me` is cached three ways and `_forkLoadPermissions` is now redundant (~12); the Dashboard `personalized` route copies upstream's (and its cache key has an interpolation slip) (~8); dead `modePicker` and labels in `word_reading_mode.dart` (~19); `forkWholePixels` belongs in `web_view_extent.dart`; `_changeReaderSettings` duplicates `_forkSetState`; `_BoHttpError.serverCode`'s `code` line is dead (BookOrbit never sends it).

### Smaller upstream surface (about 245 lines in all)

- One fork export file per upstream file for its fork imports (~78 lines; few real conflicts, since imports sit in one block).
- `library_screen.dart` ~33, `_lp_core.dart` ~29 (none of its hooks carry `// Fork`), `absorbing_card.dart` ~16, `home_screen.dart` ~12, `absorbing_shared.dart` ~10, `home_section.dart` ~10, `_lp_state.dart` ~11, `app_shell.dart` ~9, `card_buttons.dart` ~8, `stats_screen.dart` ~8, `main.dart` ~7, `book_detail_sheet.dart` ~7, `expanded_card.dart` ~7, `library_provider.dart` 3 (one `forkOnAuth`), StillBlur call sites (restores 6 deleted lines). Reader file: fork fields into two holder objects (~45), word-mode branches in `_paintSentence`/`_armSentenceAuto` behind one-line calls (~16).
- Many hooks lack the `// Fork` marker (`_lp_core.dart`, `book_detail_sheet.dart`, `library_provider.dart`, `library_screen.dart`, `expanded_card.dart` header).

### Upstream PR candidates

`absolutePositionStream` memo (redraws ~20 fps while paused), the signed-out inbox reload every frame in `settings_screen`, `TickerMode` for hidden tabs, account-switch guards in `_lp_core`, the `loadCollections` cache, `_loadQueueMode` rebuild fix, `CoverCache.keyFor` and zero fade on grid author tiles, plus the rows already marked Yes in FORK_NOTES.

## Fourth pass: review after 51e90074 and the latest fork (2026-11-15, at abab397f)

Full reports per area are in the session notes folder (`review4/`). Third-pass fixes were all confirmed in place. Upstream main is still f71a404a, so no fork copy can be dropped yet.

### Bugs (fix first)
1. Medium. `/auth/me` is cached 10 min where upstream keeps settings 30 s (`bookorbit_api_service.dart` `_accountMe`/`_mySettings`, no `// Fork` marker). A setting changed on the web or the iOS app is unseen for 10 min. Fix: restore upstream's `_mySettings`; keep the 10 min read for `_can` in a fork part.
2. Medium. Stats weeks can be saved under the wrong account (`bookorbit_open_routes.dart` `_forkSplitDays`): an account switch during a long Stats load writes A's weeks into B's store. Fix: note the account/cache generation at start, skip the save if it changed.
3. Medium. Edit metadata after a save whose reload fails keeps the old baseline (`edit_metadata_page.dart` `_load`): the bar still shows N changes, Back asks to discard, Save again re-uploads covers. Fix: take the saved state as the baseline before reloading.
4. Medium. Override publisher styling's anchor is cleared only by `_userMoved` (`ebook_reader_turns.dart` ~101-116): a search jump, sync jump or word-mode advance saves the old CFI with the new progress, so the book reopens at the wrong place.
5. Medium. 76f1dd9b removed the per-book Word/Sentence read-along toggle, but a saved per-book `read_along_mode` still overrides the global one with no way to change it (`ebook_reader_settings.dart` ~1294, ~1464).
6. Medium (pop-in). Activity precaches ebook covers at width 44 but draws them at 31 (`history_screen.dart` `_loadDay`, read sheet vs `_sessionCover`), so every reading row shows an empty frame first.
7. Low. Server-keyed caches refilled after an account switch: `_watchSummaries`, `_watchShelves`, the Dashboard settings read have no cache-generation check.
8. Low. A write clears warm responses but not `_forkInFlight`/`_forkJobPolls` (`bookorbit_perf.dart`), so a read right after a write can join a pre-write request and cache it.
9. Low. `forkSetReadingGoal` doesn't drop `listening-stats`; the goal card is stale up to 5 min.
10. Low. The merged-book id from a 404 body goes into `/books/<id>` unchecked (`bookorbit_open_routes.dart` ~42): `int.tryParse` it.
11. Low. Font family names reach the sentence/word views unquoted (`ebook_reader_view.dart` ~953/964, epubView.js ~5168): "Source Sans 3" falls back, and a server font name can add CSS.
12. Low. `_previewClip(fromEnd: true)` cuts the first preview paragraph without a leading ellipsis.
13. Low. Hidden titles and authors on Home leave cards with no accessible name (`book_card.dart`, Continue card in `home_screen.dart`).
14. Low. RTL: tap zones not mirrored; word mode swaps arrow keys (`!_sentenceMode`, still open from earlier).

### Performance
- The font CSS cache is cleared by every `notifyListeners`, and `refreshCatalog` notifies twice per sheet open, so the base64 encode the cache avoids comes back (`reader_font_service.dart`).
- Sequential awaits that could run together: `_forkYearStats` (4 requests), `forkReadTheme`, `forkFontFaces`, `timingIndexSource`; the reader settings sheet waits on two web view calls in turn.
- Timing-index narrations are never evicted (`_known`). Page-turn pictures still not disposed; full base64 font stamped into every chapter (open from earlier).

### Less fork code and surface
- Customize home's new Cards box hand-draws a segmented control: use `ForkSegmented`.
- `home_section.dart:128` hook repeats upstream's `textBlock` formula on one long line: move into `ForkDashboardCovers.textHeight`.
- Dead hook `library_grid_tiles.dart:375`; stale doc comment `series_books_fork.dart:424`; dead `ForkWordText` constants.
- `book_detail_sheet.dart:505-510` can be a one-line hook (-5).
- Missing from Copies and bypasses: `_StackedCovers._coverImage`, `_shelfCards`, the `expanded_card.dart` drag-end handler.
- FORK_NOTES points `kForkIconBar`, `kForkWavyBar`, `buildIconRow` at the wrong files.
- Many hooks lack `// Fork` markers (`bookorbit_api_service.dart`, `card_buttons.dart`, `cover_badges.dart`).
- New prefs keys without `fork_` prefix: `ereader_` spacing/indent/hyphenation/direction/appearance/publisher styling, `ereader_word_*`, `reader_fonts_bookorbit`, `watchlistRequestFormat`. Renaming needs a one-time migration.
- Missing tests: word mode logic, font CSS cache, the session-save failure path, speed pill guard, edit metadata reload, `pxLabel`/`_previewClip`.

### Upstream PRs to watch
#381 renames `_scrollToUpNext` (series sheet hooks), #476 changes page-turn direction (fork RTL turns), #455 may fix the idle redraw the fork memoizes.

## Fifth pass: review before folding into fork (2026-11-16, fork at 55b9f141)

Full reports per area are in the session notes folder (`review5/`). All fourth-pass bugs (1 to 14) were confirmed fixed, except the serial awaits. The fold grows no upstream file versus `fork`. No high findings.

### Medium (all in features merged from `fork`, not this branch)
1. iOS haptics are silent (`haptics.dart` `play` and `passFlutterHaptic`): `play` takes the 50 ms slot, then its own `HapticFeedback` call comes back through `_HapticsMessenger` and is dropped. Android is unaffected.
2. Add account while signed in to Audiobookshelf prefills the ABS URL but keeps the BookOrbit backend (`login_screen.dart` ~111 and ~131).
3. Send to E-Reader, local metadata lookup and clear, and Goodreads are gone on Audiobookshelf too (`book_menu_rows.dart`, `book_detail_redesign.dart`). Gate the removal on BookOrbit.
4. Menus drawn as lists don't scroll (`menu_list.dart` ~138); the player's More and the reader controls overflow on short or landscape screens.
4b. `forkContinueBook` has no busy guard and shows nothing while it fetches; a double tap opens the reader or starts playback twice (`open_book_from_widget.dart`). Raised from low by the user.

### Low
5. Currently Reading card's scroll ticks also reach the strip's listener (`dashboard_widgets.dart` ~473): ignore `depth != 0`.
7. Mini player's 1 s tick runs while hidden or under the full player (`mini_player.dart` ~397).
8. `VIBRATE` permission: approved by the user (recorded in FORK_NOTES). On iOS the haptics settings name Android's setting and Light/Strong do nothing; "Vibrate on taps" plays no toggle haptic; FORK_NOTES says plain buttons don't vibrate, but they do.
9. Read-only POSTs (`/books/query`, dashboard `/batch`) count as writes in `_ForkWatchingClient` and clear in-flight joins.
10. A failed widgets load refetches on every LibraryProvider notification until the server is back (`dashboard_widgets.dart` ~115, `bookorbit_widgets.dart` ~60).
11. Reader: a stale per-book `read_along_mode` key still makes settings open on "This book"; drop the key on load.
12. Reader: the font CSS cache now never shrinks (~13 MB with many families); bound it.
13. Reader (dark blink fix): on pure-black Dark, a page with one or two lines counts as blank, so the turn loses its animation after two wasted shots.
14. Reader: any tap held over 400 ms is dropped even when no word gets selected (`reader_long_press.dart`). Fixed: a held press now taps unless a word got selected.
15. Reader: page pictures are never disposed; after a turn back the next page is pictured again.
16. Still open from pass 4: serial awaits (`_forkYearStats`, `forkReadTheme`, `forkFontFaces`, the settings sheet), session-time entries in `_recent` never evicted.

### Surface and notes
17. Copies and bypasses misses `_StackedCovers._coverImage`, `_shelfCards` and the expanded_card `onVerticalDragEnd`; `buildIconRow`, `kForkIconBar` and `kForkWavyBar` rows point at the wrong files.
18. Missing `// Fork` markers (RTL key handler lines in `ebook_reader_view.dart`, 346 hunks in all); dead hook at `library_grid_tiles.dart:375`; `home_section.dart:128` and `book_detail_sheet.dart:507` hooks can shrink; `_CardsBox` should use `ForkSegmented`; two `home_screen.dart` rows in Hooks.
19. 14 prefs keys lack the `fork_` prefix (needs a migration).

### Cuts
`ForkHaptics.click()` and `frequentTick()` unused; `forkReleaseNotesUrl` ignores `tag`; `forkNoNowPlaying` duplicates `_forkPlayerTab`; `_forkDashboardSettings` is just `_mySettings()`; the publisher-styling `clearAnchor` for auto scroll is redundant; the `_shotBefore` insert-and-evict block is written twice.
