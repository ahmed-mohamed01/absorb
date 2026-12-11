<p align="center">
  <img src="https://raw.githubusercontent.com/ahmed-mohamed01/lectern/fork/assets/icon/app_icon.png" width="112" alt="Lectern icon: an open book on a book stand">
</p>

# Lectern

An audiobook and ebook app for BookOrbit and [Audiobookshelf](https://www.audiobookshelf.org/) servers, for Android.

Lectern is a personal fork of [Absorb](https://github.com/pounat/absorb) by Barnabas Apps. It keeps Absorb's player, library and offline support, and adds what I wanted for listening and reading from one BookOrbit server on one phone. Absorb's own work and credit stay with Absorb: if you want the polished, supported app, use [Absorb](https://github.com/pounat/absorb).

Lectern installs beside the official Absorb app. It has its own app id (`com.ahmed.lectern`), name, icon and `lectern://` links, so the two never catch each other's links, widgets or settings.

## What Lectern adds

- **BookOrbit as a first-class server**: libraries, progress, sessions, lists, editions, book requests and server admin, alongside Audiobookshelf.
- **A Home dashboard** of shelves you arrange yourself.
- **Ebooks next to audiobooks**: a reader with page curl or swipe turns, read-along that follows the narration, and read aloud.
- **Story guides**: characters, places and how they tie together.
- **Watchlist**: follow authors and series and see what is coming out next.
- **Sharing**: send a book to someone as a link that opens it in Lectern.
- **Offline library**: keep the whole library, covers and details on the phone for when the server is out of reach.
- **Settings sync through your BookOrbit account**, and backups that carry Lectern's own settings too.
- **Themes from BookOrbit**, haptics, and a check that asks whether you are still listening.

Lectern's own settings live in one place: Settings, then Lectern.

## Install

Download the APK from [Releases](https://github.com/ahmed-mohamed01/lectern/releases), or add this repository to [Obtainium](https://github.com/ImranR98/Obtainium). Lectern checks this repository's releases for updates.

There are no Play Store or App Store builds. iOS builds from this source but is not tested or released.

### Android Auto

Lectern is not on Google Play, so Android Auto needs unknown sources allowed:

1. Open **Android Auto** settings on your phone.
2. Tap **Version** at the bottom repeatedly to turn on developer mode.
3. Tap the three-dot menu (top right) and choose **Developer settings**.
4. Turn on **Unknown sources**.

## Servers

- **BookOrbit**: sign in with your server address and account, or with BookOrbit single sign-on.
- **Audiobookshelf**: tap "Sign in to Audiobookshelf instead" on the sign-in screen. For Audiobookshelf single sign-on, add `lectern://oauth` to the server's allowed redirect URIs.

## Issues

Report problems in this repository's [issues](https://github.com/ahmed-mohamed01/lectern/issues), not to Absorb: Absorb's developer does not support this fork.

## Development

The fork follows Absorb's `main` branch and keeps its changes small so updates merge cleanly. [`FORK_NOTES.md`](https://github.com/ahmed-mohamed01/lectern/blob/fork/FORK_NOTES.md) explains the branches, the sync steps and every change, and [`AGENTS.md`](https://github.com/ahmed-mohamed01/lectern/blob/fork/AGENTS.md) holds the rules for working on it.

## License

GPL-3.0, as Absorb. See [`LICENSE`](https://github.com/ahmed-mohamed01/lectern/blob/fork/LICENSE).

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for more details.
