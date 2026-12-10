# Book sharing (BookOrbit)

## Why
Send a book to someone on the same BookOrbit server so they land on it and read, and optionally hand them the ebook file, through Android's normal share sheet.

## Goals
- A Share row in the book's More menu and long-press sheet (no new button on the page).
- A small sheet: the link always, "Also send the file" (ebooks only, off by default).
- Message: "Title by Author" + `https://<server>/book/<id>` (BookOrbit web's book route), so it works in a browser for anyone on the server.
- Absorb is a share target for text. A BookOrbit book link shared or pasted into Absorb opens that book on the receiver's account.
- Clear message when the link is for another server or the book can't be loaded.

## Non-goals
- Sending audiobook files.
- An "Open in Absorb" button on BookOrbit web (server change).
- Verified Android App Links (impossible for arbitrary self-hosted hosts).

## Anti-goals
- Any change to Audiobookshelf behaviour: the row shows only on BookOrbit.
- Growing hotspot files; logic stays in fork files.

## Approaches
- A (picked): web link + Absorb as an ACTION_SEND text target. Always works in a browser, no server change.
- B: also an `absorb://book/<id>` link. Many chat apps don't linkify custom schemes.
- C: "Open in Absorb" on BookOrbit's web page. Best UX but a server change.

## Builder's calls
- Link parsing and message building are pure Dart in `lib/services/fork/` with tests.
- Hooks: `book_menu_rows.dart` (row), the menu's row handler, `main.dart` (incoming links), `AndroidManifest.xml` (SEND intent filter, text/plain).
- File comes from the local download when present; otherwise downloaded to a temp file first.
