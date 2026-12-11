// Lectern's own ids, in place of upstream's com.barnabas.absorb ones, so the
// fork installs and runs beside the official Absorb app without the two
// catching each other's links, widgets or shared storage. Upstream code reads
// these through one-line `// Fork` hooks; FORK_NOTES.md lists them under
// "Lectern rename". Names left as Absorb (the Kotlin package, method
// channels, prefs keys) are listed there too, kept to keep merges small.

/// The app's name as people see it.
const forkAppName = 'Lectern';

/// The spaced capitals upstream shows as its wordmark ("A B S O R B") on the
/// sign-in, loading and Absorbing screens.
const forkAppWordmark = 'L E C T E R N';

/// The Settings account row's server tag. Upstream spells it as a pun on its
/// own name ("absORB", "ABSorb"); Lectern names the server plainly.
String forkServerKindTag(bool bookOrbit) => bookOrbit ? 'BookOrbit' : 'ABS';

/// The Android application id and iOS bundle id. The dev build adds `.dev`.
const forkAppId = 'com.ahmed.lectern';

/// The URL scheme for sign-in, setup, TV pairing and book links. Upstream's
/// is `absorb`, which the official app also claims.
const forkScheme = 'lectern';

/// The iOS app group shared with the widget. It must be registered for the
/// app id in the Apple developer account.
const forkAppGroup = 'group.com.ahmed.lectern';

/// Whether a setup link's [scheme] is one Lectern reads. Links made before
/// the rename, or by the official apps, are `absorb://setup/...`; pasted
/// into Lectern they still sign in. Lectern's own links use [forkScheme].
bool forkIsSetupScheme(String scheme) {
  final s = scheme.toLowerCase();
  return s == forkScheme || s == 'absorb';
}

final _absorbWord = RegExp(r'\bAbsorb\b');

/// [text] with upstream's app name and scheme swapped for Lectern's. For
/// whole upstream texts that only use "Absorb" as the app's name, so the
/// upstream text stays as it is and one call renames it.
String forkLecternText(String text) => text
    .replaceAll('absorb://', '$forkScheme://')
    .replaceAll(_absorbWord, forkAppName);
