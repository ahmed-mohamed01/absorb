// Upstream settings and entry points the fork hides. Each flag is read by a
// one-line hook; FORK_NOTES.md lists them under "Hidden upstream UI". The
// app has other users, so only settings that are dead or wrong for the fork
// are hidden here, never ones that are a matter of taste.

import '../../l10n/app_localizations.dart';
import 'library_flow.dart';

/// Plain wording ("Play", "Now Playing", "Finished") is always on in English,
/// and the Classic wording switch is hidden there. Upstream has the plain
/// words in English only, so other languages keep the switch: their users
/// can stay on the translated "Absorb" words.
bool forkForcePlainWording(String localeName) =>
    localeName == 'en' ||
    localeName.startsWith('en_') ||
    localeName.startsWith('en-');

/// "Downloading the narration. Tap Absorb when it finishes." names the play
/// button, which reads Play where plain wording is forced.
String forkNarrationDownloadStarted(AppLocalizations l) =>
    forkForcePlainWording(l.localeName)
    ? l.narrationDownloadStarted.replaceAll(_absorbWord, 'Play')
    : l.narrationDownloadStarted;

final _absorbWord = RegExp(r'\bAbsorb\b');

/// The Goodreads button switch. The fork already hides the Goodreads row in
/// book menus, so the switch does nothing.
const kForkShowGoodreadsToggle = false;

/// The Podcast tab settings. BookOrbit has no podcasts.
bool get forkShowPodcastTab => !ForkLibraryFlow.unifiedAbsorbing;
