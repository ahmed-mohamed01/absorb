// Fork-owned: Server Admin as a row in the account sheet (Settings' account
// card, also opened from Home's corner menu), in place of the two Server
// Admin cards at the top of Settings, which `forkHomeMenu` hides. One line
// in settings_screen.dart's account sheet. New text reuses upstream's
// strings. See FORK_NOTES.md.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../screens/admin_screen.dart';
import '../../screens/bookorbit_admin_screen.dart';
import '../../utils/desktop_workspace.dart';
import '../server_admin_status_badges.dart';

/// Server Admin in the account sheet, with the issue and update badges the
/// Settings card showed. Nothing for a user who is not an admin, and
/// nothing on the desktop workspace, whose sidebar has the admin button.
class ForkServerAdminRow extends StatelessWidget {
  /// The sheet, closed before the admin page opens.
  final BuildContext sheet;

  /// Audiobookshelf items missing or invalid, from Settings.
  final int issueCount;

  /// The newer server version, when there is one.
  final String? updateVersion;

  /// Called after the Audiobookshelf admin page closes, so Settings
  /// recounts the issues.
  final VoidCallback onReturn;

  /// Creates the row.
  const ForkServerAdminRow({
    super.key,
    required this.sheet,
    required this.issueCount,
    required this.updateVersion,
    required this.onReturn,
  });

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final abs = auth.isAdmin;
    final bookOrbit = auth.bookOrbitAdmin?.any == true;
    if ((!abs && !bookOrbit) || isDesktopWorkspace(context)) return const SizedBox.shrink();
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final update = updateVersion;
    final issues = abs ? issueCount : 0;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      InkWell(
        onTap: () async {
          final navigator = Navigator.of(context);
          Navigator.pop(sheet);
          await navigator.push(MaterialPageRoute<void>(
            builder: (_) => abs ? const AdminScreen() : const BookOrbitAdminScreen(),
          ));
          if (abs) onReturn();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(children: [
            Icon(Icons.admin_panel_settings_rounded, size: 20, color: cs.onSurfaceVariant),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.serverAdmin, style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                Text(
                  abs ? l.serverAdminSubtitle : l.boAdminSubtitle,
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ]),
            ),
            if (issues > 0 || update != null) ...[
              ServerAdminStatusBadges(
                issueCount: issues,
                updateVersion: update,
                updateTooltip: update == null ? '' : l.serverUpdateAvailable(update),
              ),
              const SizedBox(width: 10),
            ],
            Icon(Icons.chevron_right_rounded, size: 18, color: cs.onSurfaceVariant),
          ]),
        ),
      ),
      Divider(height: 1, indent: 20, endIndent: 20, color: cs.onSurface.withValues(alpha: 0.06)),
    ]);
  }
}
