// Fork-owned. When a BookOrbit refresh whose answer was lost is sent again.
// Pure Dart, no Flutter, so it can be unit-tested; the guard that uses it is
// bookorbit_refresh_guard.dart.

//
// BookOrbit swaps the refresh token on every refresh and takes the old one
// back for 30 s after the swap (AUTH_REFRESH_ROTATION_GRACE_MS), handing over
// the same new pair. Later, the old token reads as stolen and the server ends
// the whole session. The swap happens after the request was sent, so retries
// that stop 25 s after a token was first sent always land inside the grace.

/// How long after a token's first send it may still be sent again.
const refreshRetryWindow = Duration(seconds: 25);

// errno values for a connection cut after it was open (reset, abort, broken
// pipe) or one that went quiet (timed out): Linux and Android, then Apple.
const _cutAfterOpen = {104, 103, 32, 110, 54, 53, 60};

/// Whether a failed send may have reached the server: the connection was cut
/// after it was open. A failed lookup, a refused or unreachable connection
/// never sent the request. [message] is the error's own text, never a string
/// that includes the request URL.
bool refreshMayHaveArrived({int? osErrorCode, required String message}) {
  if (osErrorCode != null && _cutAfterOpen.contains(osErrorCode)) return true;
  final m = message.toLowerCase();
  return m.contains('connection reset') ||
      m.contains('connection abort') ||
      m.contains('broken pipe') ||
      m.contains('connection closed');
}

class _Send {
  final DateTime first;
  var inFlight = false;
  var lost = false;
  _Send(this.first);
}

/// Each refresh token's sends: when it first went out and whether an answer
/// may have been lost.
class RefreshRetries {
  RefreshRetries({DateTime Function()? clock}) : now = clock ?? DateTime.now;

  final DateTime Function() now;
  final _sends = <String, _Send>{};

  /// Before each send of [token]. A send still out from an earlier call was
  /// given up on by its caller (a timeout), so its answer may be lost too.
  void sending(String token) {
    final t = now();
    _sends.removeWhere((_, s) => t.difference(s.first) > refreshRetryWindow);
    final s = _sends.putIfAbsent(token, () => _Send(t));
    if (s.inFlight) s.lost = true;
    s.inFlight = true;
  }

  /// BookOrbit answered [token]; nothing of it can be lost now.
  void answered(String token) => _sends.remove(token);

  /// A send of [token] its caller already gave up on finished: its answer,
  /// if it [mayHaveArrived], is lost. The caller's next send is under way, so
  /// nothing else about the token changes.
  void abandoned(String token, {required bool mayHaveArrived}) {
    if (mayHaveArrived) _sends[token]?.lost = true;
  }

  /// Whether an answer of [token] may be lost (tests read it).
  bool lostAnswer(String token) => _sends[token]?.lost ?? false;

  /// After a send of [token] failed: until when it may be sent again, or
  /// null when no answer of it may have been lost.
  DateTime? retryUntil(String token, {required bool mayHaveArrived}) {
    final s = _sends[token];
    if (s == null) return null;
    s.inFlight = false;
    if (mayHaveArrived) s.lost = true;
    if (s.lost) return s.first.add(refreshRetryWindow);
    // Nothing reached the server: a later send starts its own window.
    _sends.remove(token);
    return null;
  }
}
