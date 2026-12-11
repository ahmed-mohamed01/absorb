/// Where the fork's own links go, in place of upstream's.
library;

// Settings imports this file already, so the server tag rides along
// rather than costing settings_screen.dart another import.
export 'lectern_ids.dart' show forkServerKindTag;

/// The fork's GitHub repo, owner/name. Update checks read its releases, not
/// upstream's.
const forkRepoSlug = 'ahmed-mohamed01/lectern';
const forkRepoUrl = 'https://github.com/$forkRepoSlug';

/// Bugs & feature requests.
const forkIssuesUrl = '$forkRepoUrl/issues';

/// What's New after an update. The fork does not publish a release for
/// every build, so this opens the releases list rather than one tag.
Uri forkReleaseNotesUrl(String tag) => Uri.parse('$forkRepoUrl/releases');

/// Upstream's Discord, contact email, Buy Me a Coffee card and translation
/// invite are for upstream's own users. The fork hides them.
const forkShowUpstreamSupport = false;
