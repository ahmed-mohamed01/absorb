import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../services/player_settings.dart' show PlayerSettings;
import '../expressive.dart' show AdaptiveSpinner;

/// What an opening EPUB shows until its page is ready to read: the app's own
/// loading screen, the book's title over a spinner.
///
/// The book passes through several screens on its way in (the EPUB gate's
/// spinner, the reader's own on the page colour, the web view's black first
/// frames, the page before it jumps to the saved place), each with its own
/// colours. This one stays over all of them, so the open keeps one look and
/// one spinner, and then fades into the page.
class ForkOpeningScreen extends StatefulWidget {
  const ForkOpeningScreen({
    super.key,
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  /// How long the screen takes to give way to the page.
  static const fade = Duration(milliseconds: 150);

  /// How long a built page may take to settle before it is shown anyway.
  static const cap = Duration(seconds: 3);

  /// The page is being built and starts its [cap]. Before that the book may
  /// still be downloading, which takes as long as it takes.
  static void pageBuilt(BuildContext context) =>
      context.findAncestorStateOfType<_ForkOpeningScreenState>()?._pageBuilt();

  /// What is underneath is ready to be seen: the page, or an error. Safe to
  /// call from a build, and again later.
  static void done(BuildContext context) =>
      context.findAncestorStateOfType<_ForkOpeningScreenState>()?._done();

  @override
  State<ForkOpeningScreen> createState() => _ForkOpeningScreenState();
}

class _ForkOpeningScreenState extends State<ForkOpeningScreen> {
  bool _shown = false;
  bool _gone = false;
  Timer? _capTimer;

  /// The spacing the screen opened with: the reader hides the system bars
  /// under it, which would move the title and the spinner.
  MediaQueryData? _spacing;

  void _pageBuilt() {
    if (_shown || _capTimer != null) return;
    _capTimer = Timer(ForkOpeningScreen.cap, () {
      debugPrint('[ReaderOpen] page not settled in time, showing it');
      _done();
    });
  }

  void _done() {
    if (_shown) return;
    _shown = true;
    // A fade on e-ink is a few smeared greys, so there it just goes.
    _gone = PlayerSettings.einkMode;
    _capTimer?.cancel();
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _capTimer?.cancel();
    super.dispose();
  }

  Widget _screen(BuildContext context) {
    final live = MediaQuery.of(context);
    if (_spacing?.size != live.size) _spacing = live;
    return MediaQuery(
      data: live.copyWith(
        padding: _spacing!.padding,
        viewPadding: _spacing!.viewPadding,
      ),
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: const Center(child: AdaptiveSpinner(strokeWidth: 2)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      if (!_gone)
        IgnorePointer(
          ignoring: _shown,
          child: AnimatedOpacity(
            opacity: _shown ? 0 : 1,
            duration: ForkOpeningScreen.fade,
            onEnd: () {
              if (_shown && mounted) setState(() => _gone = true);
            },
            child: Builder(builder: _screen),
          ),
        ),
    ],
  );
}
