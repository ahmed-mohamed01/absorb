import 'package:flutter/material.dart';

// Fork-owned: the header cloud while Home shows shelves saved on an earlier
// run that the server has not confirmed yet (`forkShelvesStale`). Never
// green then: a grey syncing cloud until the fetch lands. A tap does what
// the green cloud's does (the header's go-offline gesture), so a slow server
// can still be left. Hooked from `OfflineStatusIcon`. See FORK_NOTES.md.

class ForkStaleCloud extends StatelessWidget {
  /// The header's tap while online, `OfflineStatusIcon.onTapWhenOnline`.
  final VoidCallback? onTap;

  const ForkStaleCloud({super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Showing the saved library, updating',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(
            Icons.cloud_sync_rounded,
            size: 20,
            color: cs.onSurfaceVariant.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }
}
