part of '../api_service.dart';

// A connection that drops or a VPN that comes up mid-refresh can let BookOrbit
// swap the refresh token while its answer never reaches the phone. Upstream
// tries once more 250 ms later, usually still offline, then gives up, and the
// next refresh, minutes later, sends the swapped-out token: BookOrbit ends the
// session and the user is signed out. So a refresh that may have reached the
// server is sent again while BookOrbit still takes the old token back (see
// refresh_retry.dart).
//
// A 401 or 403 that is not BookOrbit's own error body (a captive portal, a
// proxy, a VPN's block page) says nothing about the session, so it is passed
// on as a 502, which upstream treats as a failure to reach the server.

/// The sends of each refresh token. Tests swap in one with their own clock.
@visibleForTesting
RefreshRetries forkRefreshRetries = RefreshRetries();

/// The gap between retries. Tests shorten it.
@visibleForTesting
Duration forkRefreshRetryGap = const Duration(seconds: 2);

// One call stops retrying well before upstream stops waiting on it (15 s
// before the app is up, 25 s after), so no retry outlives its caller. Before
// the app is up it is shorter still, since the splash screen waits on it.
const _forkRefreshCallCap = Duration(seconds: 12);
const _forkRefreshStartupCap = Duration(seconds: 6);

Future<http.Response> _forkSendRefresh(
  String refreshToken,
  Future<http.Response> Function() send,
) async {
  final retries = forkRefreshRetries;
  final started = retries.now();
  final callEnds = started.add(
    ApiService.appReady ? _forkRefreshCallCap : _forkRefreshStartupCap,
  );
  // Past this, a caller may have stopped waiting on the first send: the
  // proactive refresh and the startup refresh wait 15 s, the longest 30 s.
  // Counting an answer the caller did use as lost costs nothing; counting one
  // it dropped as answered loses the token.
  final givenUp = started.add(const Duration(seconds: 15));

  // Whether to send again after a send that brought no answer from BookOrbit.
  Future<bool> again(Object why, {required bool mayHaveArrived}) async {
    final until = retries.retryUntil(
      refreshToken,
      mayHaveArrived: mayHaveArrived,
    );
    final next = retries.now().add(forkRefreshRetryGap);
    if (until == null || next.isAfter(until) || next.isAfter(callEnds)) {
      return false;
    }
    debugPrint(
      '[API] Refresh answer may be lost, sending again inside BookOrbit\'s grace: $why',
    );
    await Future<void>.delayed(forkRefreshRetryGap);
    return true;
  }

  var retry = false;
  while (true) {
    retries.sending(refreshToken);
    http.Response r;
    try {
      // The first send keeps upstream's own timeout; a retry gets what is left.
      r = retry
          ? await send().timeout(callEnds.difference(retries.now()))
          : await send();
    } catch (e) {
      final mayHaveArrived = e is TimeoutException || _forkMayHaveArrived(e);
      if (retries.now().isAfter(givenUp)) {
        retries.abandoned(refreshToken, mayHaveArrived: mayHaveArrived);
        rethrow;
      }
      if (!await again(e, mayHaveArrived: mayHaveArrived)) rethrow;
      retry = true;
      continue;
    }
    final fromBookOrbit = _forkIsBookOrbitPair(r) || _forkIsBookOrbitError(r);
    if (retries.now().isAfter(givenUp)) {
      // Too late for its caller, whose next send is under way: a new pair
      // here is one the phone never got.
      retries.abandoned(refreshToken, mayHaveArrived: _forkIsBookOrbitPair(r));
    } else if (fromBookOrbit) {
      retries.answered(refreshToken);
    } else if (await again(
      'HTTP ${r.statusCode} not from BookOrbit',
      mayHaveArrived: false,
    )) {
      // A portal (even one answering 200), a proxy's 502-504 or a VPN block
      // page: no word from BookOrbit, so an answer lost before is still lost.
      retry = true;
      continue;
    }
    if ((r.statusCode == 401 || r.statusCode == 403) && !fromBookOrbit) {
      debugPrint(
        '[API] Refresh refused by something other than BookOrbit (${r.statusCode}); not signing out',
      );
      return http.Response(r.body, 502, headers: r.headers);
    }
    return r;
  }
}

// BookOrbit's `_sendRefresh` sends itself through `_forkSendRefresh`, and its
// sends inside run in this zone, so they go straight out.
final _forkRefreshGuardKey = Object();

bool get _forkInRefreshGuard => Zone.current[_forkRefreshGuardKey] == true;

Future<http.Response> _forkGuarded(Future<http.Response> Function() send) =>
    runZoned(send, zoneValues: {_forkRefreshGuardKey: true});

bool _forkMayHaveArrived(Object e) => refreshMayHaveArrived(
  osErrorCode: _forkOsErrorCode(e),
  message: e is http.ClientException ? e.message : e.toString(),
);

/// package:http's socket error carries the OS error; read without dart:io,
/// which this library can't import (web).
int? _forkOsErrorCode(Object e) {
  try {
    return (e as dynamic).osError?.errorCode as int?;
  } catch (_) {
    return null;
  }
}

/// A new token pair: a 200 whose JSON carries an access token. A captive
/// portal's 200 page is not one.
bool _forkIsBookOrbitPair(http.Response r) {
  if (r.statusCode != 200) return false;
  try {
    final body = jsonDecode(r.body);
    return body is Map<String, dynamic> &&
        AuthTokens.fromResponse(body).accessToken != null;
  } catch (_) {
    return false;
  }
}

/// BookOrbit's error filter answers every refusal with its status in the body.
bool _forkIsBookOrbitError(http.Response r) {
  try {
    final body = jsonDecode(r.body);
    return body is Map && body['statusCode'] == r.statusCode;
  } catch (_) {
    return false;
  }
}
