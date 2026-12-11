<p align="center">
  <img src="https://raw.githubusercontent.com/ahmed-mohamed01/lectern/fork/assets/icon/app_icon.png" width="112" alt="Lectern icon: an open book on a book stand">
</p>

# Lectern

A personal fork of [Absorb](https://github.com/pounat/absorb), the Audiobookshelf client by Nathan Poulson, reworked to get the most out of a BookOrbit server. Audiobookshelf servers still work as they do upstream, and the official Absorb apps keep working against the same servers.

Lectern installs beside Absorb: it has its own app id (`com.ahmed.lectern`), name, icon and `lectern://` links, so the two never catch each other's links, widgets or settings.

Disclaimer: AI is heavily used in development, with thorough human oversight and testing.

## Screenshots

<p align="center">
  <img src="https://raw.githubusercontent.com/ahmed-mohamed01/lectern/fork/docs/fork/screenshots/home.webp" width="200">
  &nbsp;
  <img src="https://raw.githubusercontent.com/ahmed-mohamed01/lectern/fork/docs/fork/screenshots/book-page.webp" width="200">
  &nbsp;
  <img src="https://raw.githubusercontent.com/ahmed-mohamed01/lectern/fork/docs/fork/screenshots/player.webp" width="200">
</p>
<p align="center">
  <img src="https://raw.githubusercontent.com/ahmed-mohamed01/lectern/fork/docs/fork/screenshots/reader-settings.webp" width="200">
  &nbsp;
  <img src="https://raw.githubusercontent.com/ahmed-mohamed01/lectern/fork/docs/fork/screenshots/read-aloud.webp" width="200">
  &nbsp;
  <img src="https://raw.githubusercontent.com/ahmed-mohamed01/lectern/fork/docs/fork/screenshots/page-curl.webp" width="200">
</p>
<p align="center">
  <img src="https://raw.githubusercontent.com/ahmed-mohamed01/lectern/fork/docs/fork/screenshots/word-mode.webp" width="200">
  &nbsp;
  <img src="https://raw.githubusercontent.com/ahmed-mohamed01/lectern/fork/docs/fork/screenshots/reading-guide.webp" width="200">
  &nbsp;
  <img src="https://raw.githubusercontent.com/ahmed-mohamed01/lectern/fork/docs/fork/screenshots/stats-activity.webp" width="200">
</p>

## Lectern features

### BookOrbit

- **Built for BookOrbit**: designed mainly for [my BookOrbit fork](https://github.com/ahmed-mohamed01/bookorbit), with its Watchlist, read-along index and other features.
- **Dashboard Home**: books from all libraries in Continue Listening and Continue Reading rows. BookOrbit's widgets are ported over, and you can rearrange and edit the sections Home shows.
- **Watchlist**: follow upcoming releases and request books from inside the app.
- **Book page**: shows the available editions and keeps them in sync. Checks for a book index and can build one from the page.
- **Story Guide**: build and show story guides on the book page and in the reader.
- **BookOrbit themes**: the same looks as your BookOrbit web app.
- **Faithful to your server**: read-only libraries, series order and ratings match what BookOrbit shows.
- **Settings sync** through your BookOrbit account.

### Ebook reader

- **Realistic page turns**: Flip and Curl, like a paper book.
- **Read along**: follow the narration word by word in an ebook, in sync with the audiobook. Uses the index BookOrbit builds, with no separate read-along EPUB.
- **Read aloud**: through BookOrbit's TTS providers, or Kokoro on the device.
- **Reading Guide**: a spoiler-free cast list and chapter recaps that stop where you are.
- **Word mode**: speed reading, one word at a time.
- **Your fonts and colors**: pick a font, page color and style for all books or just one.

### Player and navigation

- **Mini player**: replaces the Absorbing cards, so what you're listening to is always one tap away.
- **Full screen player**: quick buttons to open the ebook when there is one, download the audio and more.
- **"Are you there?"**: pauses when you stop responding for too long, so you don't lose your place overnight.
- **Sharing**: send a book as a link that opens it in Lectern.
- **Offline library**: keep the whole library, covers and details on the phone for when the server is out of reach.
- **Lectern settings**: one page, Settings then Lectern, for everything the fork adds. Backups carry these settings too.

### Speed

- **Fast with large libraries**: books open instantly and scrolling stays smooth on 120 Hz screens.
- **Light on the phone**: less battery and storage use when the app is idle.

## Absorb features

Everything below comes from upstream Absorb and still works in Lectern.

- **Audiobookshelf and BookOrbit servers**, self-hosted
- **Offline playback**: download books to listen without a connection
- **Podcast support**: chaptered podcasts with rich HTML descriptions
- **Ebook reader** for EPUBs
- **Backup and restore**: export all settings to a `.absorb` file and import on any device
- **Multi-account**: sign into several servers and switch between them
- **Sleep timer** with auto-sleep scheduling and shake to reset
- **Playback speed** with a fine slider and per-book speed memory
- **Auto-rewind** after a pause, based on how long you were away
- **Equalizer** with bands and presets
- **Bookmarks** and **notes** per book or episode
- **Chapter navigation** with book and chapter progress
- **Search and filtering**: full-text search, filters by progress, genre and series, several sort modes
- **Audible ratings** and **Audnexus metadata**
- **Find missing future books** in a series via Audible's catalog
- **Android Auto and Apple CarPlay**
- **Chromecast** (Android only)
- **Google TV app** you sign in to from your phone
- **Custom headers** for reverse proxy setups
- **OIDC/SSO login**
- **Server admin**: users, backups and podcasts from the app
- **Listening stats**
- **Playlists and collections**
- **Real-time sync** of progress and library changes via socket.io
- **Home screen widgets** on Android and iOS
- **Car mode**: a large-button driving screen

Translations come from upstream's community on [Crowdin](https://crowdin.com/project/absorb). Lectern-only text is English.

## Install

Download the APK from [Releases](https://github.com/ahmed-mohamed01/lectern/releases), or add `https://github.com/ahmed-mohamed01/lectern` to [Obtainium](https://github.com/ImranR98/Obtainium). Lectern checks this repository's releases for updates. There are no Play Store or App Store builds; iOS builds from this source but is not tested or released.

To build it yourself from the `fork` branch with Flutter: the `github` flavor is the release app, and the `dev` flavor installs beside it as "Lectern Dev".

```bash
flutter build apk --release --flavor github
```

```bash
flutter build apk --release --flavor dev
```

A release build you make yourself carries upstream's build number, so it won't install over a Lectern release. Use the `dev` flavor to test beside it.

For Android Auto with a sideloaded build, turn on unknown sources in Android Auto: open its settings, tap **Version** until Developer mode is on, then in the three-dot menu open **Developer settings** and enable **Unknown sources**.

## Servers

- **BookOrbit**: sign in with your server address and account, or with BookOrbit single sign-on.
- **Audiobookshelf**: tap "Sign in to Audiobookshelf instead" on the sign-in screen. For Audiobookshelf single sign-on, add `lectern://oauth` to the server's allowed redirect URIs.

## Requirements

- A server running [my BookOrbit fork](https://github.com/ahmed-mohamed01/bookorbit) for the BookOrbit features
- Or an [Audiobookshelf](https://www.audiobookshelf.org/) server, for the upstream Absorb features
- Android 7.0+ / iOS 16+

## Issues

Report problems in this repository's [issues](https://github.com/ahmed-mohamed01/lectern/issues), not to Absorb: Absorb's developer does not support this fork.

## Development

Lectern follows Absorb's `main` branch and keeps its changes small so updates merge cleanly. [`FORK_NOTES.md`](https://github.com/ahmed-mohamed01/lectern/blob/fork/FORK_NOTES.md) explains the branches, the sync steps, releases and every change, and [`AGENTS.md`](https://github.com/ahmed-mohamed01/lectern/blob/fork/AGENTS.md) holds the rules for working on it.

## License

Absorb was created by Nathan Poulson ([pounat/absorb](https://github.com/pounat/absorb)).

Copyright (C) 2026 Nathan Poulson
Modifications copyright (C) 2026 ahmed-mohamed01

Lectern is heavily modified from the original. It is distributed under the same license.

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program. If not, see <https://www.gnu.org/licenses/>.
