part of '../login_screen.dart';

/// The login screen opens on BookOrbit and hides upstream's server type
/// picker and its "BookOrbit support is new" notice.
const kForkBookOrbitLogin = true;

extension _ForkLoginBackend on _LoginScreenState {
  /// Upstream's `_buildBackendPicker` selection change, for the fork link.
  void _forkPickBackend(ServerBackend picked) {
    if (picked == _backend) return;
    // ignore: invalid_use_of_protected_member
    setState(() {
      _backend = picked;
      _oidcConfig = null;
      _loginError = null;
      _apiKeyController.clear();
    });
    _revalidateServer();
  }

  /// The card's heading names the server type, since the picker is gone.
  String _forkConnectLabel(String upstream) => kForkBookOrbitLogin
      ? ForkLoginBackendLink.connectLabel(_backend)
      : upstream;

  Widget _forkBackendLink() {
    if (!kForkBookOrbitLogin) return const SizedBox.shrink();
    return ForkLoginBackendLink(
      backend: _backend,
      onPick: _isConnecting || _isOidcLoading ? null : _forkPickBackend,
    );
  }
}
