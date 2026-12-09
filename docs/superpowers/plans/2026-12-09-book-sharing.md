# Book sharing Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Share a BookOrbit book from the More menu as a web link, optionally with the EPUB, and open shared links in Absorb.

**Architecture:** Pure link logic in `lib/services/fork/book_share_link.dart`; UI in `lib/widgets/fork/book_share_sheet.dart`; incoming links via a fork Android activity that turns ACTION_SEND text into an `absorb://book?link=` VIEW intent for `MainActivity`, which `app_links` already streams to `AuthGate`.

**Tech Stack:** Flutter, Provider, share_plus 10, app_links 7, Kotlin.

**Spec:** `docs/superpowers/specs/2026-12-09-book-sharing-design.md`

## Global Constraints
- Share row only when `auth.isBookOrbit`; Audiobookshelf unchanged.
- Link: `<server root>/book/<id>`, never with user info, query or fragment.
- File option only for a server ebook; off by default; no audiobook files.
- Upstream hooks marked `// Fork`, recorded in FORK_NOTES.md; no new dependency.

## Review Focus
- Server URL with trailing slash, sub-path or credentials: link keeps sub-path, drops credentials (unit test).
- Shared text with surrounding words or several URLs: first `/book/<id>` link wins (unit test).
- Link for another server or host spelled in another case/port: mismatch message, nothing opened (unit test on `sameServer`).
- Link arrives before login finishes: handled once auth is ready, not dropped.
- File download fails: toast, nothing shared, sheet stays usable.

---

### Task 1: Link logic
**Files:** Create `lib/services/fork/book_share_link.dart`, `test/fork/book_share_link_test.dart`
**Produces:** `Uri bookShareUrl(String baseUrl, String bookId)`, `String bookShareText(String title, String? author, Uri url)`, `({Uri server, String bookId})? parseBookShareLink(String text)`, `bool sameServer(Uri a, Uri b)`, `String? sharedTextFromAppLink(Uri uri)` (reads `absorb://book?link=`).
- [ ] Tests first, then code; `flutter test test/fork/book_share_link_test.dart` passes.

### Task 2: Menu row and share sheet
**Files:** Modify `lib/widgets/fork/book_menu_rows.dart` (add `BookMenuRow.share` after `saveToDevice` group, when `bookOrbit && online`), `lib/widgets/fork/book_detail_redesign.dart` (case), create `lib/widgets/fork/book_share_sheet.dart` (`showBookShareSheet(context, {api, itemId, title, author, ebookFile})`), test in `test/fork/book_menu_rows_test.dart`.
- [ ] File toggle downloads via `api.buildEbookUrl` + `api.mediaHeaders` with the shared client into the temp dir, then `Share.shareXFiles` with the text; otherwise `Share.share`.

### Task 3: Receiving
**Files:** Create `android/app/src/main/kotlin/com/barnabas/absorb/ForkShareReceiver.kt`, `lib/services/fork/book_link_opener.dart`; hook `AndroidManifest.xml` (activity + SEND text/plain filter), `lib/main.dart` (`_queueSetupLink`: one early return).
- [ ] Opener waits for auth ready, checks `sameServer`, calls `showBookDetailSheet` on `rootNavigatorKey` context, else toast.

### Task 4: Notes and checks
- [ ] FORK_NOTES rows, `flutter analyze`, `flutter test`, `python3 scripts/fork/surface.py`, emulator run.
