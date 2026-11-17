// Fork-owned: opens connections to the BookOrbit server when a finger lands
// on the screen after a quiet spell. See FORK_NOTES.md.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:http/http.dart' as http;

/// On mobile data, the first requests after a few quiet seconds each waited
/// about a second: the shared client had closed its idle connections (the
/// server's proxy drops them, see `shared_http_client_io.dart`), so each had
/// to open a new one, often with the radio waking up too. A tap on a book
/// comes a moment after the finger lands, so a touch after a quiet spell
/// opens a few connections with the server's health check (a few bytes,
/// no sign-in), and the book's requests find them open.
class ForkConnectionWarmer {
  ForkConnectionWarmer._();

  /// The client the BookOrbit requests go through (`bookorbit_perf.dart`).
  static http.Client? client;

  /// Quiet for this long, the next touch opens connections again; under the
  /// shared client's 5 s idle timeout, so touches keep them open.
  static const quietSpell = Duration(milliseconds: 2500);

  /// About as many requests as a book's sheet sends at once.
  static const connections = 3;

  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  static String? _apiRoot;
  static DateTime? _lastActivity;
  static bool _started = false;

  /// Listens for touches anywhere in the app; called once from `main`.
  static void start() {
    if (_started) return;
    _started = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
      if (event is PointerDownEvent) warm();
    });
  }

  /// A request went to [url]: the connections are in use, and a BookOrbit
  /// URL says where the server's API is.
  static void noteRequest(Uri url) {
    _lastActivity = now();
    _apiRoot = apiRootOf(url) ?? _apiRoot;
  }

  /// `https://host[/prefix]/api/v1` for a BookOrbit API URL, else null (an
  /// Audiobookshelf server, the media proxy on this phone).
  @visibleForTesting
  static String? apiRootOf(Uri url) {
    if (url.isScheme('http') && (url.host == '127.0.0.1' || url.host == 'localhost')) return null;
    final at = url.path.indexOf('/api/v1/');
    if (at < 0) return null;
    return '${url.scheme}://${url.authority}${url.path.substring(0, at + 7)}';
  }

  /// Opens [connections] connections if the app has been quiet for
  /// [quietSpell] and has talked to a BookOrbit server.
  static void warm() {
    final c = client;
    final root = _apiRoot;
    final last = _lastActivity;
    if (c == null || root == null) return;
    if (last != null && now().difference(last) < quietSpell) return;
    _lastActivity = now();
    final health = Uri.parse('$root/health');
    for (var i = 0; i < connections; i++) {
      unawaited(c.get(health).timeout(const Duration(seconds: 10)).then<void>((_) {}, onError: (Object _) {}));
    }
  }

  /// Signed out or switched account: the last server is no longer the one
  /// to warm, until a request names the next.
  static void forget() => _apiRoot = null;

  @visibleForTesting
  static void reset() {
    client = null;
    _apiRoot = null;
    _lastActivity = null;
    now = DateTime.now;
  }
}
