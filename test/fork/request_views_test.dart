import 'package:absorb/services/fork/request_views.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Everything is the server\'s grouped count, else the views summed', () {
    final c = ForkRequestViewCounts.fromJson({
      'active': 8,
      'needs_action': 2,
      'in_progress': 1,
      'finished': 5,
      'closed': 1,
      'hidden': 4,
      'awaitingManualPick': 0,
    });
    expect(c.of(ForkRequestView.everything), 8);
    expect(ForkRequestViewCounts.fromJson({'needs_action': 2, 'finished': 5}).of(ForkRequestView.everything), 7);
    expect(c.of(ForkRequestView.needsAction), 2);
    expect(c.of(ForkRequestView.hidden), 4);
    expect(ForkRequestViewCounts.fromJson(null).of(ForkRequestView.everything), 0);
  });

  test('views and sorts carry what the server takes', () {
    expect(ForkRequestView.everything.server, isNull);
    expect(ForkRequestView.needsAction.server, 'needs_action');
    expect(ForkRequestSort.requested.sortBy, 'createdAt');
    expect(ForkRequestSort.requested.sortDir, 'desc');
    expect(ForkRequestSort.title.sortDir, 'asc');
  });

  test('totals and requesters', () {
    expect(forkRequestTotalsOf({'mineTotal': 3, 'allTotal': 12}), (mine: 3, all: 12));
    expect(forkRequestTotalsOf('nope'), isNull);
    expect(forkRequestersOf([
      {'userId': 1, 'username': 'ahmed', 'name': 'Ahmed'},
      {'userId': 2, 'username': 'sam', 'name': ''},
      {'username': 'no id'},
    ]), [(id: 1, name: 'Ahmed'), (id: 2, name: 'sam')]);
  });

  test('steps follow the status', () {
    expect(forkRequestSteps('pending'), (done: 1, active: null, failed: false));
    expect(forkRequestSteps('downloading'), (done: 3, active: 3, failed: false));
    expect(forkRequestSteps('available').done, 5);
    expect(forkRequestSteps('failed').failed, isTrue);
    expect(forkRequestStepLabels, hasLength(5));
  });

  test('sources: answered first, then the ones still asking, each once', () {
    final s = forkReleaseSources({
      'indexers': [
        {'indexerId': 1, 'indexerName': 'MyAnonaMouse', 'color': 'yellow', 'ok': true, 'count': 0},
        {'indexerId': 2, 'indexerName': 'Prowlarr', 'color': null, 'ok': false, 'count': 0, 'failure': 'timeout'},
      ],
      'pending': [
        {'indexerId': 3, 'indexerName': 'Shelfmark', 'color': 'blue'},
        {'indexerId': 1, 'indexerName': 'MyAnonaMouse', 'color': 'yellow'},
      ],
    });
    expect(s.map((x) => x.name), ['MyAnonaMouse', 'Prowlarr', 'Shelfmark']);
    expect(s.last.pending, isTrue);
    expect(forkSourceCount(s[0]), 'no matches');
    expect(forkSourceCount(s[1]), 'failed');
    expect(forkSourceCount(const ForkReleaseSource(id: 9, name: 'x', count: 1)), '1 release');
    expect(forkSourceCount(const ForkReleaseSource(id: 9, name: 'x', count: 4)), '4 releases');
    expect(forkIndexerColors['yellow'], isNotNull);
  });

  test('the uncovered line', () {
    expect(forkUncoveredLine(0), isNull);
    expect(forkUncoveredLine(1), '1 enabled source does not carry this kind of book');
    expect(forkUncoveredLine(2), '2 enabled sources do not carry this kind of book');
  });

  test('server-sent events', () {
    final p = ForkSseParser();
    final out = <ForkSseEvent>[];
    for (final line in [
      ': keep-alive',
      'event: progress',
      'data: {"releases":[],',
      'data: "pending":[]}',
      '',
      '',
      'event: result',
      'data:{"done":true}',
      '',
    ]) {
      final e = p.add(line);
      if (e != null) out.add(e);
    }
    expect(out.map((e) => e.event), ['progress', 'result']);
    expect(out.first.data, {'releases': [], 'pending': []});
    expect(out.last.data, {'done': true});
  });

  test('typing a title folds the author; typing an author narrows the title', () {
    final idle = forkSearchRow(titleFocused: false, authorFocused: false, hasTitle: false, hasAuthor: false);
    expect(idle.authorFolded, isFalse);
    expect(idle.title, greaterThan(idle.author));
    final title = forkSearchRow(titleFocused: true, authorFocused: false, hasTitle: true, hasAuthor: false);
    expect(title.authorFolded, isTrue);
    final author = forkSearchRow(titleFocused: false, authorFocused: true, hasTitle: true, hasAuthor: false);
    expect(author.authorFolded, isFalse);
    expect(author.author, greaterThan(author.title));
    // Both filled, title being edited: the title takes most of the row.
    final both = forkSearchRow(titleFocused: true, authorFocused: false, hasTitle: true, hasAuthor: true);
    expect(both.title, greaterThan(both.author));
    expect(both.authorFolded, isFalse);
  });

  test('language names', () {
    expect(forkLanguageName('en'), 'English');
    expect(forkLanguageName('de-DE'), 'German');
    expect(forkLanguageName('xx'), 'xx');
    expect(forkLanguageName(null), 'Any language');
  });
}
