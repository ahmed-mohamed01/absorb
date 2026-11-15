import 'package:absorb/services/fork/dashboard_layout_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> shelf(String id, String type, {bool enabled = true, int order = 0, Object? extra}) => {
      'id': id,
      'type': type,
      'label': type,
      'enabled': enabled,
      'order': order,
      'limit': 20,
      'rows': 1,
      if (extra != null) 'extra': extra,
    };

ForkDashboardLayout layout() => ForkDashboardLayout.fromSettings({
      'dashboardShelfConfig': {
        'syncAcrossSessions': true,
        'shelfLayout': 'wide',
        'scrollers': [
          shelf('3', 'random', order: 3),
          shelf('1', 'continue-listening', order: 1, extra: 'kept'),
          shelf('9', 'want-to-read', enabled: false, order: 2),
          shelf('2', 'recently-added', order: 4),
          shelf('7', 'some-future-type', order: 5),
        ],
      },
      'dashboardConfig': {
        'readingGoal': 30,
        'widgets': [
          {'id': '1', 'type': 'reading-streak', 'enabled': true, 'order': 1},
          {'id': '2', 'type': 'reading-dna', 'enabled': true, 'order': 2},
          {'id': '3', 'type': 'currently-reading', 'enabled': true, 'order': 3},
          {'id': '4', 'type': 'reading-goal', 'enabled': false, 'order': 4},
        ],
      },
    });

List<String> ids(List<Map<String, dynamic>> l) => [for (final m in l) '${m['id']}'];
List<String> types(List<Map<String, dynamic>> l) => [for (final m in l) '${m['type']}'];

void main() {
  test('reads shelves in order and drops types it cannot write back', () {
    final l = layout();
    expect(ids(l.scrollers), ['1', '9', '3', '2']);
    expect(ids(l.shownShelves), ['1', '3', '2']);
    expect(types(l.shownWidgets), ['reading-streak', 'currently-reading']);
  });

  test('falls back to BookOrbit web defaults', () {
    final l = ForkDashboardLayout.fromSettings(const {});
    expect(types(l.shownShelves), ['recently-added', 'random', 'continue-reading', 'continue-listening']);
    expect(l.widgets, hasLength(12));
    expect(types(l.shownWidgets), ['reading-streak', 'currently-reading', 'reading-goal', 'reading-rhythm']);
  });

  test('moves past shown neighbours only, hidden ones keep their place', () {
    final l = layout();
    l.moveShelf('3', -1);
    expect(ids(l.shownShelves), ['3', '1', '2']);
    expect(ids(l.scrollers), ['3', '9', '1', '2']);
    l.moveShelf('3', -1); // already first
    l.moveShelf('2', 1); // already last
    expect(ids(l.shownShelves), ['3', '1', '2']);
  });

  test('moving widgets skips types the app does not draw', () {
    final l = layout();
    l.moveWidget('currently-reading', -1);
    expect(types(l.shownWidgets), ['currently-reading', 'reading-streak']);
    expect(types(l.widgets), ['currently-reading', 'reading-dna', 'reading-streak', 'reading-goal']);
  });

  test('removing hides, and Add brings it back after the shown shelves', () {
    final l = layout();
    l.removeShelf('1');
    expect(ids(l.shownShelves), ['3', '2']);
    final choices = l.shelfChoices([(id: 4, name: 'Unread sci-fi')]);
    expect([for (final c in choices) c.label], [
      'continue-listening',
      'want-to-read',
      'Continue Reading',
      'Up Next in Series',
      'Unread sci-fi',
    ]);
    expect(l.addShelf(choices.first), isTrue);
    expect(ids(l.shownShelves), ['3', '2', '1']);
    expect(l.scrollers.firstWhere((m) => m['id'] == '1')['extra'], 'kept');
  });

  test('new shelves get the next id and smart scopes their scope', () {
    final l = layout();
    l.addShelf(const ForkShelfChoice(label: 'Sci-fi', type: 'smart-scope', smartScopeId: 4));
    final added = l.shownShelves.last;
    expect(added['id'], '10');
    expect(added['smartScopeId'], 4);
    expect(l.shelfChoices([(id: 4, name: 'Sci-fi')]).where((c) => c.type == 'smart-scope'), isEmpty);
  });

  test('stops at eight shown shelves', () {
    final l = ForkDashboardLayout(scrollers: [for (var i = 1; i <= 8; i++) shelf('$i', 'random')], widgets: []);
    expect(l.canAddShelf, isFalse);
    expect(l.addShelf(const ForkShelfChoice(label: 'x', type: 'want-to-read')), isFalse);
  });

  test('adding a widget re-enables it after the shown ones', () {
    final l = layout();
    expect(l.widgetChoices, ['reading-rhythm', 'reading-goal']);
    l.addWidget('reading-goal');
    l.addWidget('reading-rhythm');
    expect(types(l.shownWidgets), ['reading-streak', 'currently-reading', 'reading-goal', 'reading-rhythm']);
    expect(l.widgets.where((m) => m['type'] == 'reading-goal'), hasLength(1));
  });

  test('the patch keeps other fields, turns on sync and renumbers', () {
    final l = layout()..moveShelf('2', -1);
    final patch = l.settingsPatch({
      'dashboardShelfConfig': {'shelfLayout': 'two-columns', 'syncAcrossSessions': false},
      'dashboardConfig': {'readingGoal': 42, 'libraryIds': [1]},
    });
    final shelves = patch['dashboardShelfConfig'] as Map;
    expect(shelves['shelfLayout'], 'two-columns');
    expect(shelves['syncAcrossSessions'], isTrue);
    // Shown shelves first, then the hidden one.
    expect([for (final m in shelves['scrollers'] as List) (m['id'], m['order'])],
        [('1', 1), ('2', 2), ('3', 3), ('9', 4)]);
    final widgets = patch['dashboardConfig'] as Map;
    expect(widgets['readingGoal'], 42);
    expect(widgets['libraryIds'], [1]);
    expect([for (final m in widgets['widgets'] as List) m['order']], [1, 2, 3, 4]);
  });

  test('the patch leaves out the part that did not change', () {
    final l = layout();
    final current = {
      'dashboardShelfConfig': {'syncAcrossSessions': false},
      'dashboardConfig': {'readingGoal': 1},
    };
    expect(l.settingsPatch(current, shelves: false).keys, ['dashboardConfig']);
    expect(l.settingsPatch(current, widgets: false).keys, ['dashboardShelfConfig']);
    final edited = l.copy()..moveWidget('currently-reading', -1);
    expect(edited.widgetsDiffer(l), isTrue);
    expect(edited.shelvesDiffer(l), isFalse);
  });

  test('a full list takes no new shelf, so no hidden one is pushed out', () {
    final l = ForkDashboardLayout(
      scrollers: [
        shelf('1', 'recently-added', enabled: false),
        for (var i = 2; i <= 7; i++) shelf('$i', 'random'),
        shelf('8', 'want-to-read', enabled: false),
      ],
      widgets: [],
    );
    expect(l.canAddShelf, isTrue);
    final choices = l.shelfChoices([(id: 4, name: 'Sci-fi')]);
    expect([for (final c in choices) c.existingId], ['1', '8']);
    expect(l.addShelf(const ForkShelfChoice(label: 'Sci-fi', type: 'smart-scope', smartScopeId: 4)), isFalse);
    expect(l.addShelf(choices.last), isTrue);
    final saved = (l.settingsPatch(const {})['dashboardShelfConfig'] as Map)['scrollers'] as List;
    expect([for (final m in saved) m['id']], ['2', '3', '4', '5', '6', '7', '8', '1']);
  });

  test('never writes more than eight shelves, so the web shows the same ones', () {
    final l = ForkDashboardLayout(
      scrollers: [
        for (var i = 1; i <= 8; i++) shelf('$i', 'random'),
        shelf('9', 'want-to-read', enabled: false),
      ],
      widgets: [],
    );
    final saved = (l.settingsPatch(const {})['dashboardShelfConfig'] as Map)['scrollers'] as List;
    expect([for (final m in saved) m['id']], ['1', '2', '3', '4', '5', '6', '7', '8']);
  });

  test('numeric ids and string scope ids are read as the web reads them', () {
    final l = ForkDashboardLayout.fromSettings({
      'dashboardShelfConfig': {
        'scrollers': [
          {'id': 3, 'type': 'random', 'order': 1},
          {'id': '4', 'type': 'smart-scope', 'smartScopeId': '7', 'order': 2},
          {'id': '5', 'type': 'smart-scope', 'smartScopeId': 8, 'enabled': false, 'order': 3},
        ],
      },
    });
    expect(ids(l.scrollers), ['3', '4', '5']);
    expect(l.scrollers[1]['smartScopeId'], 7);
    final choices = l.shelfChoices([(id: 7, name: 'Shown'), (id: 9, name: 'New')]);
    // Scope 7 is already shown; scope 8 no longer exists, so its hidden shelf is not offered.
    expect([for (final c in choices) c.label], ['Continue Listening', 'Continue Reading', 'Recently Added',
        'Up Next in Series', 'Want to Read', 'New']);
  });

  test('copy is deep', () {
    final a = layout();
    final b = a.copy()..removeShelf('1');
    expect(ids(a.shownShelves), ['1', '3', '2']);
    expect(ids(b.shownShelves), ['3', '2']);
  });
}
