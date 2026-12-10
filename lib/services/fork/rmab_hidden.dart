/// Upstream's ReadMeABook integration is switched off for every server type,
/// Audiobookshelf included: the fork's user does not use it, and BookOrbit
/// has its own book requests. The upstream code stays only so merges stay
/// clean, and must act as if deleted. FORK_NOTES.md ("Hidden upstream UI")
/// lists every gate; test/fork/rmab_hidden_test.dart catches new call sites.
const forkShowRmab = false;
