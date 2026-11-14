import 'package:absorb/widgets/fork/publisher_styling.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Map<String, Object?>? values(PublisherStyling styling) => styling.values(
    fontFamily: 'serif',
    lineHeight: 1.4,
    paragraphSpacing: 0,
    verticalMargin: 16,
  );

  test('saves the switch for only the selected book', () async {
    final styling = PublisherStyling('first-book');
    await styling.load();
    expect(values(styling), isNull);

    await styling.change(true, () async => true);
    final reopened = PublisherStyling('first-book');
    final other = PublisherStyling('second-book');
    await reopened.load();
    await other.load();
    expect(values(reopened)?['paragraphSpacing'], 0);
    expect(values(other), isNull);
  });

  test('ignores the placeholder while a saved percentage is pending', () {
    final styling = PublisherStyling('book');
    expect(
      styling.anchorForReload('first page', waitingForProgress: true),
      isNull,
    );
    expect(styling.anchor, isNull);
  });

  test('keeps the original passage across toggles until navigation', () {
    final styling = PublisherStyling('book');
    expect(
      styling.anchorForReload('passage', waitingForProgress: false),
      'passage',
    );
    expect(
      styling.anchorForReload(
        'earlier page boundary',
        waitingForProgress: false,
      ),
      'passage',
    );
    styling.clearAnchor();
    expect(
      styling.anchorForReload('new page', waitingForProgress: false),
      'new page',
    );
  });
}
