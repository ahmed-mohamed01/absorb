import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

// Fork-owned: the "couldn't load" view fork screens share: an optional icon,
// the message and a Retry button.

class ForkLoadFailed extends StatelessWidget {
  const ForkLoadFailed({
    super.key,
    this.icon,
    required this.message,
    required this.onRetry,
    this.color,
  });

  final IconData? icon;
  final String message;
  final VoidCallback onRetry;

  /// The message's colour. Defaults to the surface's variant text colour.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final icon = this.icon;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 40,
                color: cs.onSurfaceVariant.withValues(alpha: 0.4),
              ),
              const SizedBox(height: 12),
            ],
            Text(
              message,
              textAlign: TextAlign.center,
              style: tt.bodyMedium?.copyWith(
                color: color ?? cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: onRetry,
              child: Text(AppLocalizations.of(context)!.retry),
            ),
          ],
        ),
      ),
    );
  }
}
