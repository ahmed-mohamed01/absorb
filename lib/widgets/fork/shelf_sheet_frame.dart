import 'package:flutter/material.dart';

import '../../main.dart' show flatNotifier;
import '../cover_glow.dart';
import '../stackable_sheet.dart';
import '../../services/fork/theme/corners.dart';
import 'theme/backdrop.dart';

// Fork-owned: the background of a Home shelf's sheet (section_detail_sheet.dart),
// so the sheet carries Home's own background (upstream's cover glow, or the
// BookOrbit theme's backdrop). See FORK_NOTES.md.
// Also the helpers that open other sheets in the same frame (Themes,
// notifications, Customize home's pickers).

/// A shelf sheet's frame: rounded at the top, on Home's background with its
/// cover glow (or the theme's backdrop; neither on the flat background), with
/// the drag handle the shared sheet would otherwise draw on its plain sheet
/// colour. Open the sheet with `showHandle: false`.
class ForkShelfSheetFrame extends StatelessWidget {
  /// The sheet's content, under the handle.
  final Widget child;

  /// Creates the frame around [child].
  const ForkShelfSheetFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        // The corner setting's sheet corner; upstream's 28 under Absorb corners.
        borderRadius: BorderRadius.vertical(top: Radius.circular(ForkCorners.sheet ?? 28)),
      ),
      child: Stack(children: [
        if (!flatNotifier.value) Positioned.fill(child: forkGlowOr(context, const CoverGlow())),
        Column(children: [
          const SizedBox(height: 12),
          Container(
            width: 32,
            height: 4,
            decoration: BoxDecoration(
              color: cs.onSurfaceVariant.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 12),
          // Rows ripple on the frame's colour, not under it.
          Expanded(child: Material(type: MaterialType.transparency, child: child)),
        ]),
      ]),
    );
  }
}

/// Opens [builder]'s content in the same sheet as a Home shelf's: the
/// stackable sheet in [ForkShelfSheetFrame]. Hand the scroll controller to
/// the content's list so dragging the list drags the sheet.
Future<T?> forkShowShelfSheet<T>(
  BuildContext context,
  Widget Function(BuildContext context, ScrollController scrollController) builder,
) => showStackableSheet<T>(
  context: context,
  useSafeArea: true,
  maxChildSize: 0.95,
  builder: (context, scrollController) => ForkShelfSheetFrame(child: builder(context, scrollController)),
);

/// A sheet's header row as a Home shelf's sheet draws it
/// (section_detail_sheet.dart): an accent icon, the title, then [trailing].
class ForkSheetHeader extends StatelessWidget {
  /// The icon before the title.
  final IconData icon;

  /// The title.
  final String title;

  /// What sits at the end of the row, if anything.
  final Widget? trailing;

  /// Creates the header.
  const ForkSheetHeader({super.key, required this.icon, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, trailing == null ? 20 : 8, 0),
      child: SizedBox(
        height: 40,
        child: Row(children: [
          Icon(icon, size: 20, color: cs.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          ?trailing,
        ]),
      ),
    );
  }
}
