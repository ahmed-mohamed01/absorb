import 'package:flutter/material.dart';

import '../../utils/app_platform.dart';
import '../action_pill.dart';

export 'book_menu_rows.dart';
export 'book_share_sheet.dart' show showBookShareSheet;

/// Menus are lists of rows rather than grids of boxes.
bool get forkMenuLists => true;

/// Phones have no Now Playing (Absorbing) page any more, so nothing offers
/// to add a book to it or take one off it. The list itself stays: playing
/// a book still puts it there, and the player button opens from it.
bool get forkNoNowPlaying => !AppPlatform.lacksPhonePlugins;

/// What the player button's nav slot is called where a tab is named (the
/// tab hold shortcuts), in place of Now Playing.
const forkPlayerTabLabel = 'Player';

/// One row of a menu as the book page draws them: an icon, a label and an
/// optional [detail] on the right. [tint] colours the whole row (Delete),
/// [iconColor] just the icon; [selected] highlights the row in [accent]
/// with a tick, and a disabled row is dimmed.
class ForkMenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? tint;
  final Color? iconColor;
  final bool selected;
  final bool enabled;
  final Color? accent;
  final String? detail;
  final double minHeight;

  const ForkMenuRow({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.onLongPress,
    this.tint,
    this.iconColor,
    this.selected = false,
    this.enabled = true,
    this.accent,
    this.detail,
    this.minHeight = 48,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final mark = accent ?? cs.primary;
    final dim = enabled ? null : cs.onSurface.withValues(alpha: 0.38);
    return Material(
      color: selected ? mark.withValues(alpha: 0.12) : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: enabled ? onTap : null,
        onLongPress: enabled ? onLongPress : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: dim ?? tint ?? iconColor ?? cs.onSurfaceVariant,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    label,
                    style: tt.bodyLarge?.copyWith(
                      color: dim ?? tint,
                      fontWeight: selected ? FontWeight.w600 : null,
                    ),
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    detail!,
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
                if (selected) Icon(Icons.check_rounded, size: 20, color: mark),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The thin rule between a menu's groups.
Widget forkMenuRule(BuildContext context) => Divider(
  height: 13,
  indent: 16,
  endIndent: 16,
  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.10),
);

/// [ActionPillGrid]'s items as menu rows, one under another. A pill's tint
/// colours its icon, as it did in the grid.
class ForkMenuList extends StatelessWidget {
  final List<ActionPillData> items;
  const ForkMenuList({super.key, required this.items});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final it in items)
        ForkMenuRow(
          icon: it.icon,
          label: it.label,
          onTap: it.onTap,
          onLongPress: it.onLongPress,
          iconColor: it.tint,
          enabled: it.enabled,
        ),
    ],
  );
}

/// A sheet's menu rows one under another. Rows built from a `MoreMenuItem`
/// whose accent is not the sheet's [accent] (Remove in red, a saved download
/// in green) keep that colour on their icon, as the grid's pills did.
class ForkMenuColumn extends StatelessWidget {
  final Color accent;
  final List<Widget> children;
  const ForkMenuColumn({
    super.key,
    required this.accent,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => _ForkMenuAccent(
    accent: accent,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class _ForkMenuAccent extends InheritedWidget {
  final Color accent;
  const _ForkMenuAccent({required this.accent, required super.child});

  @override
  bool updateShouldNotify(_ForkMenuAccent old) => old.accent != accent;
}

/// `MoreMenuItem` as a menu row. [ink] is its accent made safe for e-ink.
/// A disabled item still takes the tap (it explains itself with a toast)
/// and is only dimmed.
Widget forkMoreMenuRow(
  BuildContext context, {
  required IconData icon,
  required String label,
  required Color accent,
  required Color ink,
  required bool active,
  required bool enabled,
  required VoidCallback onTap,
}) {
  final sheet = context
      .dependOnInheritedWidgetOfExactType<_ForkMenuAccent>()
      ?.accent;
  final own = sheet != null && accent.toARGB32() != sheet.toARGB32();
  return ForkMenuRow(
    icon: icon,
    label: label,
    onTap: onTap,
    selected: active,
    accent: ink,
    iconColor: own ? ink : null,
    tint: enabled
        ? null
        : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38),
  );
}
