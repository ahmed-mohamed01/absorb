import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../main.dart' show rootNavigatorKey;
import '../../providers/auth_provider.dart';
import '../../services/fork/book_share_link.dart';
import '../book_detail_sheet.dart' show showBookDetailSheet;
import '../overlay_toast.dart';

// Fork-owned: opens a BookOrbit book link shared into Absorb (the Android
// share target, ForkShareReceiver.kt, forwards it as lectern://book?link=).
// The hook is one line in main.dart's AuthGate. See FORK_NOTES.md.

const _kNotABookLink = "That link isn't a BookOrbit book.";
const _kSignIn = 'Sign in to your BookOrbit server, then open the link again.';
const _kNoAccess = "This book isn't available to your account. It may be in a library you can't open, or it was removed.";
const _kOffline = "Can't reach your server. Open the link again when you're online.";
String _otherServer(String host) => "This book is on $host. You're signed in to another server.";

/// How long the book is looked up before giving up as offline.
const _kLookupCap = Duration(seconds: 10);

final _queue = ShareLinkQueue();

/// Listens to the account while a link waits; removed once it is handed out.
VoidCallback? _waiter;

/// Takes an incoming app link when it is a shared book; false leaves it to
/// the other link handlers. The book opens once the app has finished
/// loading the account, on the reader's own account.
bool forkQueueBookLink(BuildContext context, Uri uri) {
  final text = sharedTextFromAppLink(uri);
  if (text == null) return false;
  // Android replays a dead task's first intent when the app is reopened;
  // only a link the share target has just handed over is acted on.
  if (!isFreshAppLink(uri, DateTime.now())) return true;
  final auth = context.read<AuthProvider>();
  // Loading covers a cold start and an account switch; once done the
  // account is settled, signed in or not.
  final now = _queue.offer(text, loading: auth.isLoading);
  if (now != null) return _hand(auth, now);
  if (_waiter == null) {
    void waiter() {
      final ready = _queue.take(loading: auth.isLoading);
      if (ready != null) _hand(auth, ready);
    }

    _waiter = waiter;
    auth.addListener(waiter);
  }
  return true;
}

bool _hand(AuthProvider auth, String text) {
  final waiter = _waiter;
  _waiter = null;
  if (waiter != null) auth.removeListener(waiter);
  WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_open(auth, text)));
  WidgetsBinding.instance.scheduleFrame();
  return true;
}

Future<void> _open(AuthProvider auth, String text) async {
  // The navigator's own context sits above its overlay, so toasts go
  // through the navigator.
  void toast(String message, IconData icon) =>
      showNavigatorOverlayToast(rootNavigatorKey.currentState, message, icon: icon);
  final link = parseBookShareLink(text);
  final api = auth.apiService;
  if (link == null) return toast(_kNotABookLink, Icons.link_off_rounded);
  if (auth.isSignedOut || !auth.isAuthenticated || !auth.isBookOrbit || api == null) {
    return toast(_kSignIn, Icons.link_off_rounded);
  }
  if (!onServer(link.server, [auth.serverUrl, auth.localServerUrl])) {
    return toast(_otherServer(link.server.host), Icons.dns_outlined);
  }
  // Looked up first, so a book the account can't open says so instead of
  // opening an empty page.
  Map<String, dynamic>? item;
  var unreachable = false;
  try {
    item = await api.getLibraryItem(link.bookId).timeout(_kLookupCap);
  } catch (_) {
    unreachable = true;
  }
  if (item == null) {
    return unreachable || !auth.serverReachable
        ? toast(_kOffline, Icons.cloud_off_rounded)
        : toast(_kNoAccess, Icons.lock_outline_rounded);
  }
  final context = rootNavigatorKey.currentContext;
  if (context == null || !context.mounted) return;
  showBookDetailSheet(context, link.bookId);
}
