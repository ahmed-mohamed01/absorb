import 'package:flutter/material.dart';

import '../../services/server_backend.dart';

/// The fork is mainly a BookOrbit app, so the login screen opens on
/// BookOrbit with no server type picker. This small link under the sign-in
/// card switches to the other server type and back.
class ForkLoginBackendLink extends StatelessWidget {
  const ForkLoginBackendLink({
    super.key,
    required this.backend,
    required this.onPick,
  });

  final ServerBackend backend;

  /// Null while signing in, which disables the link.
  final ValueChanged<ServerBackend>? onPick;

  static ServerBackend other(ServerBackend b) =>
      b.isBookOrbit ? ServerBackend.audiobookshelf : ServerBackend.bookorbit;

  static String label(ServerBackend b) => b.isBookOrbit
      ? 'Sign in to Audiobookshelf instead'
      : 'Sign in to BookOrbit instead';

  static String connectLabel(ServerBackend b) => b.isBookOrbit
      ? 'Connect to BookOrbit server'
      : 'Connect to Audiobookshelf server';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pick = onPick;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Center(
        child: TextButton(
          key: const Key('fork-login-backend-link'),
          onPressed: pick == null ? null : () => pick(other(backend)),
          style: TextButton.styleFrom(
            foregroundColor: cs.onSurfaceVariant.withValues(alpha: 0.7),
            visualDensity: VisualDensity.compact,
            textStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
              decoration: TextDecoration.underline,
            ),
          ),
          child: Text(label(backend)),
        ),
      ),
    );
  }
}
