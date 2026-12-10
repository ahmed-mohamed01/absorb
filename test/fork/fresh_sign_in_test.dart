import 'package:absorb/providers/auth_provider.dart';
import 'package:absorb/providers/library_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An AuthProvider whose sign-in state the test flips, the way the real one
/// changes under the library: the same object, signed out and then signed in.
class _Auth extends AuthProvider {
  bool signedIn = false;

  @override
  bool get isAuthenticated => signedIn;
  @override
  bool get isSignedOut => false;
  @override
  String? get userId => signedIn ? '1' : null;
  @override
  String? get serverUrl => 'https://bookorbit.test';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // The account load checks the network; answer as on Wi-Fi.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (call) async => ['wifi'],
    );
  });

  test(
    'signing in on the same AuthProvider after it was signed out loads the account',
    () async {
      final auth = _Auth();
      final library = LibraryProvider()..updateAuth(auth);
      expect(library.isLoading, isFalse);

      auth.signedIn = true;
      library.updateAuth(auth);

      // A duplicate update returns before this; only the fresh sign-in path
      // marks the library loading while it fetches the new account.
      expect(library.isLoading, isTrue);
      // Let the account load the sign-in started finish inside the test.
      await pumpEventQueue();
    },
  );
}
