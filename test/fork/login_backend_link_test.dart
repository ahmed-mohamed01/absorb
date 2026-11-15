import 'package:absorb/services/server_backend.dart';
import 'package:absorb/widgets/fork/login_backend_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  test('the link offers the other server type', () {
    expect(
      ForkLoginBackendLink.other(ServerBackend.bookorbit),
      ServerBackend.audiobookshelf,
    );
    expect(
      ForkLoginBackendLink.other(ServerBackend.audiobookshelf),
      ServerBackend.bookorbit,
    );
  });

  test('the heading names the server type', () {
    expect(
      ForkLoginBackendLink.connectLabel(ServerBackend.bookorbit),
      'Connect to BookOrbit server',
    );
    expect(
      ForkLoginBackendLink.connectLabel(ServerBackend.audiobookshelf),
      'Connect to Audiobookshelf server',
    );
  });

  testWidgets('on BookOrbit, tapping picks Audiobookshelf', (tester) async {
    ServerBackend? picked;
    await tester.pumpWidget(
      _wrap(
        ForkLoginBackendLink(
          backend: ServerBackend.bookorbit,
          onPick: (b) => picked = b,
        ),
      ),
    );
    expect(find.text('Sign in to Audiobookshelf instead'), findsOneWidget);
    await tester.tap(find.byKey(const Key('fork-login-backend-link')));
    expect(picked, ServerBackend.audiobookshelf);
  });

  testWidgets('on Audiobookshelf, it offers BookOrbit back', (tester) async {
    await tester.pumpWidget(
      _wrap(
        ForkLoginBackendLink(
          backend: ServerBackend.audiobookshelf,
          onPick: (_) {},
        ),
      ),
    );
    expect(find.text('Sign in to BookOrbit instead'), findsOneWidget);
  });

  testWidgets('disabled while signing in', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const ForkLoginBackendLink(
          backend: ServerBackend.bookorbit,
          onPick: null,
        ),
      ),
    );
    final button = tester.widget<TextButton>(
      find.byKey(const Key('fork-login-backend-link')),
    );
    expect(button.onPressed, isNull);
  });
}
