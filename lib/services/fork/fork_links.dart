/// Where the fork's own links go, in place of upstream's.
const forkRepoUrl = 'https://github.com/ahmed-mohamed01/absorb';

/// Bugs & feature requests.
const forkIssuesUrl = '$forkRepoUrl/issues';

/// What's New after an update. The fork does not publish a release for
/// every build, so this opens the releases list rather than one tag.
Uri forkReleaseNotesUrl(String tag) => Uri.parse('$forkRepoUrl/releases');

/// Upstream's Discord, contact email, Buy Me a Coffee card and translation
/// invite are for upstream's own users. The fork hides them.
const forkShowUpstreamSupport = false;
