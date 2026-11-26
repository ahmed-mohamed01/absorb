import 'package:absorb/services/fork/requests_library.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const me = 'https://books.example|u1';

  test('opens on the search, or on My requests for a list link', () {
    final r = ForkRequestsLibrary();
    expect(r.active, isFalse);
    r.open(account: me);
    expect(r.active, isTrue);
    expect(r.tab, ForkRequestsLibrary.tabRequest);
    r.open(account: me, openList: true);
    expect(r.tab, ForkRequestsLibrary.tabMine);
  });

  test('a query starts the search; an empty open keeps it only while shown', () {
    final r = ForkRequestsLibrary();
    r.open(account: me, query: '  Dune ');
    expect(r.query, 'Dune');
    final gen = r.queryGen;
    // Still on the requests: the search stays.
    r.open(account: me);
    expect(r.query, 'Dune');
    expect(r.queryGen, gen);
    r.open(account: me, query: 'Emma');
    expect(r.queryGen, gen + 1);
    // A later visit with no query starts empty.
    r.close();
    r.open(account: me);
    expect(r.query, '');
    expect(r.queryGen, gen + 2);
  });

  test('another account never gets the last search', () {
    final r = ForkRequestsLibrary();
    r.open(account: me, query: 'Dune');
    r.open(account: 'https://books.example|u2');
    expect(r.query, '');
  });

  test('shows only for the account that opened them, until closed', () {
    final r = ForkRequestsLibrary();
    r.open(account: me);
    expect(r.showsFor(me), isTrue);
    expect(r.showsFor('https://books.example|u2'), isFalse);
    var notified = 0;
    r.addListener(() => notified++);
    r.close();
    expect(r.showsFor(me), isFalse);
    r.close();
    expect(notified, 1);
  });

  test('All is a pill only for managers', () {
    final r = ForkRequestsLibrary();
    r.open(account: me);
    expect(r.pills.map((p) => p.label), ['Request', 'Mine']);
    r.setCanManage(me, true);
    expect(r.pills.map((p) => p.label), ['Request', 'Mine', 'All']);
    r.selectTab(ForkRequestsLibrary.tabAll);
    expect(r.tab, ForkRequestsLibrary.tabAll);
    // Rights that lapse move the view off All.
    r.setCanManage(me, false);
    expect(r.tab, ForkRequestsLibrary.tabMine);
    // Another account's answer is not this one's.
    r.setCanManage('other|x', true);
    expect(r.canManage, isFalse);
  });

  test('a new account forgets the last rights', () {
    final r = ForkRequestsLibrary();
    r.open(account: me);
    r.setCanManage(me, true);
    r.open(account: 'other|x');
    expect(r.canManage, isNull);
    expect(r.pills.length, 2);
  });

  test('tapping the shown pill asks for its settings', () {
    final r = ForkRequestsLibrary();
    r.open(account: me);
    final gen = r.sheetGen;
    r.selectTab(ForkRequestsLibrary.tabMine);
    expect(r.sheetGen, gen);
    r.selectTab(ForkRequestsLibrary.tabMine);
    expect(r.sheetGen, gen + 1);
    expect(r.tab, ForkRequestsLibrary.tabMine);
  });

  test('totals show on Mine and All, and belong to one account', () {
    final r = ForkRequestsLibrary();
    r.open(account: me);
    r.setCanManage(me, true);
    expect(r.pills.map((p) => p.count), [null, null, null]);
    r.setTotals(me, (mine: 3, all: 9));
    expect(r.pills.map((p) => p.count), [null, 3, 9]);
    r.setTotals('other|x', (mine: 1, all: 1));
    expect(r.pills[1].count, 3);
    r.open(account: 'other|x');
    expect(r.pills[1].count, isNull);
  });

  test('account key', () {
    expect(ForkRequestsLibrary.accountOf('s', 'u'), 's|u');
    expect(ForkRequestsLibrary.accountOf(null, null), '|');
  });
}
