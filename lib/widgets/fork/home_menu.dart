// Fork-owned: the two buttons in Home's top corner. The first opens a menu
// with the signed-in user and server, Customize home, Themes and Settings;
// the second, a bell with the unread count, opens BookOrbit's notifications
// (notifications_sheet.dart). Hooked from home_screen.dart's header
// actions.
// New text is plain constants (FORK_NOTES rule 4). See FORK_NOTES.md.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'theme/backdrop.dart' show forkBackdropBehind;
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../screens/app_shell.dart';
import '../../services/api_service.dart';
import '../../services/bookorbit_notification_socket.dart';
import '../home_customize_sheet.dart';
import 'home_edit.dart';
import 'notifications_sheet.dart';
import 'theme/theme_screen.dart';

/// Whether Home shows these buttons in place of upstream's tune button.
bool get forkHomeMenu => true;

/// Home's corner buttons: the menu, and the bell on BookOrbit.
class ForkHomeCornerButtons extends StatelessWidget {
  /// Creates the buttons.
  const ForkHomeCornerButtons({super.key});

  // The Dashboard gets Customize home; a library's Home keeps upstream's
  // shelf sheet, which it used to open from its own tune button.
  void _customize(BuildContext context) {
    if (context.read<LibraryProvider>().homeDashboard) {
      ForkHomeEdit.instance.start(context);
    } else {
      HomeCustomizeSheet.show(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final edit = ForkHomeEdit.instance;
    return ListenableBuilder(
      listenable: edit,
      builder: (context, _) {
        if (!edit.editing) return _buttons(context);
        // Home outlives an account switch; a draft from another account, or
        // with a library's Home showing, ends.
        context.watch<AuthProvider>();
        context.select<LibraryProvider, bool>((l) => l.homeDashboard);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) edit.checkAccount(context);
        });
        return _EditButtons(edit: edit);
      },
    );
  }

  Widget _buttons(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final offline = context.select<LibraryProvider, bool>((l) => l.isOffline);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CornerButton(icon: Icons.tune_rounded, tooltip: 'Home menu', onTap: (anchor) => _showMenu(context, anchor)),
        if (auth.isBookOrbit && !offline) _BellButton(homeContext: context),
      ],
    );
  }

  void _showMenu(BuildContext context, Rect anchor) {
    final auth = context.read<AuthProvider>();
    final offline = context.read<LibraryProvider>().isOffline;
    final stale = context.read<LibraryProvider>().forkShelvesStale;
    final name = auth.username?.trim();
    final url = auth.serverUrl ?? '';
    final host = Uri.tryParse(url)?.host;
    _showAnchored(
      context,
      anchor: anchor,
      width: 248,
      builder: (ctx) {
        void pick(VoidCallback action) {
          Navigator.pop(ctx);
          action();
        }

        return _MenuPanel(
          name: name == null || name.isEmpty ? 'Account' : name,
          server: host == null || host.isEmpty ? url : host,
          online: !offline && !stale,
          onAccount: () => pick(AppShell.forkOpenAccountMenu),
          onSettings: () => pick(() => AppShell.switchToTab(4)),
          onCustomize: offline ? null : () => pick(() => _customize(context)),
          onThemes: () => pick(() => ForkThemeScreen.show(context)),
        );
      },
    );
  }
}

/// Cancel and Done in the corner while Home is being edited. Back cancels
/// too, through the shell (`forkHomeEditBack`).
class _EditButtons extends StatelessWidget {
  final ForkHomeEdit edit;
  const _EditButtons({required this.edit});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          onPressed: edit.saving ? null : () => edit.cancel(context),
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          child: const Text('Cancel'),
        ),
        const SizedBox(width: 4),
        FilledButton(
          onPressed: edit.saving ? null : () => edit.save(context),
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(forkControlRadius(context))),
            minimumSize: const Size(72, 36),
          ),
          child: edit.saving
              ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary))
              : const Text('Done', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

/// A square-ish corner button in the header's style. [onTap] gets the
/// button's place on screen, for a panel to hang from.
class _CornerButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final void Function(Rect anchor) onTap;
  final Widget? badge;

  const _CornerButton({required this.icon, required this.tooltip, required this.onTap, this.badge});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: cs.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(forkControlRadius(context)),
        child: InkWell(
          borderRadius: BorderRadius.circular(forkControlRadius(context)),
          onTap: () {
            final box = context.findRenderObject() as RenderBox?;
            if (box == null || !box.hasSize) return;
            onTap(box.localToGlobal(Offset.zero) & box.size);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(forkControlRadius(context)),
              border: Border.all(color: cs.onSurface.withValues(alpha: 0.08)),
            ),
            child: SizedBox(
              height: 20,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 18, color: cs.onSurfaceVariant),
                  if (badge != null) Positioned(top: -9, right: -12, child: badge!),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows [builder]'s panel hanging under [anchor], its right edge on the
/// anchor's, kept on screen. Tapping outside closes it.
Future<void> _showAnchored(
  BuildContext context, {
  required Rect anchor,
  required double width,
  required WidgetBuilder builder,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black26,
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (ctx, _, __) {
      final size = MediaQuery.sizeOf(ctx);
      final w = width.clamp(0.0, size.width - 24);
      final left = (anchor.right - w).clamp(12.0, size.width - w - 12);
      return Stack(
        children: [
          Positioned(
            left: left,
            top: anchor.bottom + 8,
            width: w,
            child: Material(type: MaterialType.transparency, child: builder(ctx)),
          ),
        ],
      );
    },
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          alignment: Alignment.topRight,
          scale: Tween(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// The panel's frame: the sheet colour, a hairline, small corners.
class _Panel extends StatelessWidget {
  final Widget child;
  const _Panel({required this.child});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(forkCornerRadius(context)),
        border: Border.all(color: cs.outlineVariant),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 16, offset: Offset(0, 6))],
      ),
      // Inside the 1 px border, so the backdrop leaves its corners showing.
      child: forkBackdropBehind(
        context,
        child,
        borderRadius: BorderRadius.circular(
          math.max(0, forkCornerRadius(context) - 1),
        ),
      ),
    );
  }
}

class _MenuPanel extends StatelessWidget {
  final String name;
  final String server;
  final bool online;
  final VoidCallback onAccount;
  final VoidCallback onSettings;
  final VoidCallback? onCustomize;
  final VoidCallback onThemes;

  const _MenuPanel({
    required this.name,
    required this.server,
    required this.online,
    required this.onAccount,
    required this.onSettings,
    required this.onCustomize,
    required this.onThemes,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return _Panel(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onAccount,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(forkControlRadius(context)),
                    ),
                    child: Text(
                      name.characters.first.toUpperCase(),
                      style: tt.titleMedium?.copyWith(color: cs.onPrimaryContainer, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: online ? Colors.green.shade500 : cs.onSurfaceVariant.withValues(alpha: 0.5),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                server,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant.withValues(alpha: 0.6)),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.5)),
          const SizedBox(height: 4),
          _MenuRow(icon: Icons.dashboard_customize_outlined, label: 'Customize home', onTap: onCustomize),
          _MenuRow(icon: Icons.palette_outlined, label: 'Themes', onTap: onThemes),
          _MenuRow(icon: Icons.settings_outlined, label: 'Settings', onTap: onSettings),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _MenuRow({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = onTap == null ? cs.onSurface.withValues(alpha: 0.38) : cs.onSurface;
    return Semantics(
      button: true,
      enabled: onTap != null,
      excludeSemantics: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Icon(icon, size: 20, color: onTap == null ? color : cs.onSurfaceVariant),
              const SizedBox(width: 14),
              Text(label, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color)),
            ],
          ),
        ),
      ),
    );
  }
}

class _BellButton extends StatefulWidget {
  /// Home's context, which outlives the bell, for what the sheet opens.
  final BuildContext homeContext;

  const _BellButton({required this.homeContext});

  @override
  State<_BellButton> createState() => _BellButtonState();
}

class _BellButtonState extends State<_BellButton> {
  final _feed = BookOrbitNotificationSocket.instance;
  int? _lastCount;

  // The account last asked about; a fresh token or server makes a new one.
  ApiService? _checked;

  @override
  void initState() {
    super.initState();
    _feed.unread.addListener(_onUnread);
  }

  @override
  void dispose() {
    _feed.unread.removeListener(_onUnread);
    super.dispose();
  }

  // Asks once per account whether it may see notifications. Without the
  // socket (a proxy that drops WebSockets) the count comes from REST, as
  // Settings' tile used to fetch it.
  Future<void> _checkAccess() async {
    if (!mounted) return;
    final api = context.read<AuthProvider>().apiService;
    if (api == null) return;
    var allowed = ForkNotifications.allowed[api];
    if (allowed == null) {
      allowed = await api.hasServerNotifications();
      ForkNotifications.allowed[api] = allowed;
      if (!mounted) return;
      setState(() {});
    }
    if (!allowed || !identical(api, _checked)) return;
    if (_feed.unreadFor(api) == null) {
      final count = await api.unreadNotificationCount();
      if (count != null && _feed.unreadFor(api) == null) _feed.unread.value = (api: api, count: count);
    }
    _onUnread();
  }

  // A new count means the list changed: fetch it now, so the sheet is
  // ready before it is opened.
  void _onUnread() {
    if (!mounted) return;
    final api = context.read<AuthProvider>().apiService;
    if (api == null || ForkNotifications.allowed[api] != true) return;
    final count = _count(api);
    if (ForkNotifications.itemsFor(api) != null && count == _lastCount) return;
    _lastCount = count;
    unawaited(ForkNotifications.refresh(api));
  }

  int _count(ApiService api) {
    final v = _feed.unread.value;
    return v != null && identical(v.api, api) ? v.count : 0;
  }

  @override
  Widget build(BuildContext context) {
    final api = context.watch<AuthProvider>().apiService;
    if (!identical(api, _checked)) {
      _checked = api;
      _lastCount = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkAccess());
    }
    // Not for this account: no bell. Until it is known, the bell shows, so
    // the usual case never appears late.
    if (api == null || ForkNotifications.allowed[api] == false) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return ValueListenableBuilder(
      valueListenable: _feed.unread,
      builder: (context, _, __) {
        final count = _count(api);
        final label = AppLocalizations.of(context)!.notifications;
        return Padding(
          padding: const EdgeInsets.only(left: 8),
          child: _CornerButton(
            icon: count > 0 ? Icons.notifications_rounded : Icons.notifications_none_rounded,
            tooltip: count > 0 ? '$label, $count unread' : label,
            badge: count == 0
                ? null
                : ExcludeSemantics(
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 16),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(color: cs.error, borderRadius: BorderRadius.circular(6)),
                      child: Text(
                        count > 99 ? '99+' : '$count',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: cs.onError, fontSize: 10, height: 1.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
            onTap: (_) => ForkNotifications.open(widget.homeContext),
          ),
        );
      },
    );
  }
}
