part of '../app_shell.dart';

// Fork: phones have no Absorbing tab. Its nav slot is `ForkNavPlayerButton`,
// a button into the full player, which grows out of it and shrinks back
// into it. Everything that used to switch to the Absorbing tab opens the
// player instead. The Absorbing page itself (`AbsorbingScreen`) is
// untouched upstream code; it is only built, out of sight, to show its
// queue sheet. Desktop keeps the tab. See FORK_NOTES.md, "Hidden upstream
// UI", for what to watch in upstream syncs.

/// Whether the shell hides the Absorbing tab behind the player button.
bool get _forkPlayerTab => !AppPlatform.lacksPhonePlugins;

/// The nav bar's player button (one shell at a time).
final _forkNavPlayerKey = GlobalKey();

extension _ForkPlayerTab on _AppShellState {
  /// The phone shell with `ForkNavPlayerButton` raised over the nav bar's
  /// Absorbing icon, the tab's label left under it. It is laid over the
  /// whole shell, not put in the bar, because the bar clips what pokes out
  /// of it and a destination's icon takes taps only inside 24 dp. It rides
  /// with the bar when scrolling hides it. With nothing to open it draws
  /// nothing and the bar's own icon shows.
  Widget _forkWithPlayerButton(Widget scaffold) {
    if (!_forkPlayerTab) return scaffold;
    final podcastsShown = _podcastsShown(context.read<LibraryProvider>());
    final tabs = _destTabs(podcastsShown);
    final slot = tabs.indexOf('absorbing');
    if (slot < 0) return scaffold;
    final mq = MediaQuery.of(context);
    final landscape =
        mq.size.shortestSide < 600 && mq.orientation == Orientation.landscape;
    // Where the bar draws the icon: its 32 dp indicator sits centred with
    // the label under it, or alone in the short landscape bar.
    final barH = landscape
        ? 56.0
        : (NavigationBarTheme.of(context).height ?? 80.0);
    final iconBottom = landscape ? barH / 2 + 16 : (barH - 52) / 2 + 32;
    final inset = mq.padding.bottom;
    final w = mq.size.width / tabs.length;
    const box = 160.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        scaffold,
        Positioned(
          left: w * slot + w / 2 - box / 2,
          width: box,
          height: box,
          bottom: inset + barH - iconBottom - 2,
          child: AnimatedBuilder(
            animation: _navBarAnimController,
            builder: (context, child) {
              final shown = _navBarAnimController.value;
              if (shown < 0.02) return const SizedBox.shrink();
              return Transform.translate(
                offset: Offset(0, (1 - shown) * (barH + inset + 40)),
                child: child,
              );
            },
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ForkNavPlayerButton(
                coverKey: _forkNavPlayerKey,
                frontItem: _frontAbsorbingItem,
                coverSide: landscape ? 40 : 60,
                onOpen: () => unawaited(_forkOpenPlayer()),
                onPlayPause: () => _runNavHoldAction('playPause'),
                onLongPress: () {
                  HapticFeedback.mediumImpact();
                  unawaited(_runNavHold('absorbing'));
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The player button's centre as an alignment on the screen, or null when
  /// the nav bar isn't showing it.
  Alignment? _forkNavPlayerOrigin() {
    if (!_forkPlayerTab) return null;
    final box = _forkNavPlayerKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final screen = MediaQuery.sizeOf(context);
    if (screen.isEmpty) return null;
    final c = box.localToGlobal(box.size.center(Offset.zero));
    // A nav bar slid away by scrolling leaves its button below the screen.
    if (c.dy > screen.height) return null;
    return Alignment(
      (c.dx / screen.width) * 2 - 1,
      (c.dy / screen.height) * 2 - 1,
    );
  }

  /// The player's route: from the nav button, with the queue in More.
  PageRoute<void> _forkPlayerRoute(Map<String, dynamic> item) =>
      ForkExpandedCardRoute(
        collapseOrigin: _forkNavPlayerOrigin(),
        child: ExpandedCard(
          item: item,
          player: _player,
          onManageQueue: _forkPlayerTab ? _forkOpenQueueManager : null,
        ),
      );

  /// A tap on the nav slot that is the player button opens the player
  /// instead of a page. Returns whether it did.
  bool _forkOpensPlayer(int page) {
    if (page != 2 || !_forkPlayerTab) return false;
    unawaited(_forkOpenPlayer());
    return true;
  }

  /// Opens the full player: the loaded book's or, with nothing loaded, the
  /// front Absorbing card's, ready to resume.
  ///
  /// [waitForBook] is for upstream's "go to Absorbing" callers, which mostly
  /// start playback right after: the player opens once that book has loaded,
  /// so it never shows the old book and then swaps. When nothing starts
  /// within a moment it opens on the loaded book, and with none loaded it
  /// opens nothing (a caller like adding an account starts no playback).
  Future<void> _forkOpenPlayer({bool waitForBook = false}) async {
    if (!mounted || _expandedIsOpen) return;
    if (waitForBook) {
      await _forkPlaybackSettled();
      if (!mounted || _expandedIsOpen || !_player.hasBook) return;
      await _openExpandedPlayer();
      return;
    }
    if (_player.hasBook) {
      await _openExpandedPlayer();
      return;
    }
    final front = _frontAbsorbingItem();
    if (front == null) {
      showOverlayToast(
        context,
        AppLocalizations.of(context)!.navHoldNothingPlaying,
        icon: Icons.play_disabled_rounded,
      );
      return;
    }
    _expandedIsOpen = true;
    _syncPlayerOnScreen();
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(_forkPlayerRoute(front));
    _expandedIsOpen = false;
    _syncPlayerOnScreen();
  }

  /// Waits for playback a caller is starting: until a new book finishes
  /// loading, or play resumes, or 400 ms pass with nothing starting.
  Future<void> _forkPlaybackSettled() async {
    final startItem = _player.currentItemId;
    final wasPlaying = _player.isPlaying;
    final settled = Completer<void>();
    var loading = _player.isLoadingNewItem;
    void onChange() {
      if (_player.isLoadingNewItem) {
        loading = true;
        return;
      }
      final started =
          loading ||
          _player.currentItemId != startItem ||
          (_player.isPlaying && !wasPlaying);
      if (started && !settled.isCompleted) settled.complete();
    }

    _player.addListener(onChange);
    final grace = Timer(const Duration(milliseconds: 400), () {
      if (!loading && !settled.isCompleted) settled.complete();
    });
    await settled.future.timeout(const Duration(seconds: 8), onTimeout: () {});
    grace.cancel();
    _player.removeListener(onChange);
  }

  /// Opens the queue sheet. It lives on the Absorbing page, which phones
  /// don't show, so the page is built out of sight first when it isn't yet.
  void _forkOpenQueueManager() {
    if (AbsorbingScreen.openQueueManager(context)) return;
    // ignore: invalid_use_of_protected_member
    setState(() => _ensurePageBuilt(2));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AbsorbingScreen.openQueueManager(context);
    });
  }
}

const bool _kForkShellLayout = true;
