// Fork-owned: the editable layout behind Home's Customize mode, which is the
// BookOrbit Dashboard's shelves (`dashboardShelfConfig.scrollers`) and its
// widgets (`dashboardConfig.widgets`) plus the app-only "hide the widget
// strip" switch. Pure Dart so the editing rules are testable; the server
// read and write live in bookorbit_dashboard_edit.dart. See FORK_NOTES.md.

import 'dart:convert';

import 'dashboard_widgets_model.dart';

/// BookOrbit's most shelves a Dashboard fetches at once.
const forkMaxDashboardShelves = 8;

/// BookOrbit web's own label for each shelf type, used for new shelves.
const forkShelfTypeLabels = {
  'continue-listening': 'Continue Listening',
  'continue-reading': 'Continue Reading',
  'recently-added': 'Recently Added',
  'random': 'Discover Something New',
  'up-next-in-series': 'Up Next in Series',
  'want-to-read': 'Want to Read',
  'smart-scope': 'Smart Scope',
};

/// BookOrbit web's default shelves, for an account that never saved any.
List<Map<String, dynamic>> forkDefaultScrollers() => [
      {'id': '2', 'type': 'recently-added', 'label': 'Recently Added', 'enabled': true, 'order': 1, 'limit': 20, 'rows': 1},
      {'id': '3', 'type': 'random', 'label': 'Discover Something New', 'enabled': true, 'order': 2, 'limit': 20, 'rows': 1},
      {'id': '1', 'type': 'continue-reading', 'label': 'Continue Reading', 'enabled': true, 'order': 3, 'limit': 20, 'rows': 1},
      {'id': '5', 'type': 'continue-listening', 'label': 'Continue Listening', 'enabled': true, 'order': 4, 'limit': 20, 'rows': 1},
      {'id': '6', 'type': 'want-to-read', 'label': 'Want to Read', 'enabled': false, 'order': 5, 'limit': 20, 'rows': 1},
      {'id': '4', 'type': 'up-next-in-series', 'label': 'Up Next in Series', 'enabled': false, 'order': 6, 'limit': 20, 'rows': 1},
    ];

/// BookOrbit web's default widgets, for an account that never saved any.
/// Kept whole so saving from the app does not change the web's widgets.
List<Map<String, dynamic>> forkDefaultWidgets() => [
      for (final (i, t) in const [
        ('reading-streak', true),
        ('currently-reading', true),
        ('reading-goal', true),
        ('reading-dna', true),
        ('monthly-challenge', true),
        ('highlight-of-the-day', true),
        ('neglected-gems', true),
        ('reading-rhythm', true),
        ('diversity-score', true),
        ('library-overview', false),
        ('year-projection', false),
        ('long-wait', false),
      ].indexed)
        {'id': '${i + 1}', 'type': t.$1, 'enabled': t.$2, 'order': i + 1},
    ];

/// Something the Add sheet can put on Home.
class ForkShelfChoice {
  /// The label it is listed under.
  final String label;

  /// The shelf type.
  final String type;

  /// An existing hidden shelf this re-enables, or null for a new one.
  final String? existingId;

  /// The Smart Scope a new smart-scope shelf shows.
  final int? smartScopeId;

  /// Creates a choice.
  const ForkShelfChoice({required this.label, required this.type, this.existingId, this.smartScopeId});
}

/// The Dashboard layout being edited. Every list keeps the raw server maps,
/// so fields this app does not know survive a save.
class ForkDashboardLayout {
  /// Every shelf, shown or hidden, in display order.
  final List<Map<String, dynamic>> scrollers;

  /// Every widget, any type, in display order.
  final List<Map<String, dynamic>> widgets;

  /// Whether Home hides its widget strip (this app only).
  bool hideWidgets;

  /// Creates a layout from the given lists.
  ForkDashboardLayout({required this.scrollers, required this.widgets, this.hideWidgets = false});

  /// Reads the layout from the user's settings, falling back to BookOrbit
  /// web's defaults for whatever the account never saved.
  factory ForkDashboardLayout.fromSettings(Map<String, dynamic> settings, {bool hideWidgets = false}) {
    List<Map<String, dynamic>> maps(Object? raw) => [
          if (raw is List)
            for (final m in raw)
              if (m is Map) Map<String, dynamic>.from(m),
        ];
    num orderOf(Map<String, dynamic> m) => m['order'] is num ? m['order'] as num : 1 << 30;
    List<Map<String, dynamic>> sorted(List<Map<String, dynamic>> list) {
      final indexed = list.indexed.toList()
        ..sort((a, b) {
          final c = orderOf(a.$2).compareTo(orderOf(b.$2));
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
      return [for (final e in indexed) e.$2];
    }

    final shelf = settings['dashboardShelfConfig'];
    var scrollers = [
      for (final m in sorted(maps(shelf is Map ? shelf['scrollers'] : null)))
        // BookOrbit web reads a numeric id as its string, and a stored
        // Smart Scope id as a number, so this does too.
        if (forkShelfTypeLabels.containsKey(m['type']) && (m['id'] is String || m['id'] is num))
          {
            ...m,
            'id': '${m['id']}',
            if (m.containsKey('smartScopeId')) 'smartScopeId': _scopeId(m['smartScopeId']),
          },
    ];
    if (scrollers.isEmpty) scrollers = forkDefaultScrollers();
    final config = settings['dashboardConfig'];
    var widgets = sorted(maps(config is Map ? config['widgets'] : null));
    if (widgets.isEmpty) widgets = forkDefaultWidgets();
    return ForkDashboardLayout(scrollers: scrollers, widgets: widgets, hideWidgets: hideWidgets);
  }

  /// A deep copy, for a draft that Cancel can throw away.
  ForkDashboardLayout copy() => ForkDashboardLayout(
        scrollers: [for (final m in scrollers) Map<String, dynamic>.from(m)],
        widgets: [for (final m in widgets) Map<String, dynamic>.from(m)],
        hideWidgets: hideWidgets,
      );

  static bool _on(Map<String, dynamic> m) => m['enabled'] != false;

  static int? _scopeId(Object? v) => v is num ? v.toInt() : num.tryParse('${v ?? ''}')?.toInt();

  /// The shelves Home shows, in order.
  List<Map<String, dynamic>> get shownShelves => [for (final m in scrollers) if (_on(m)) m];

  /// Whether another shelf fits under BookOrbit's limit.
  bool get canAddShelf => shownShelves.length < forkMaxDashboardShelves;

  // BookOrbit web adds a new shelf only while the whole list is under the limit.
  bool get _roomForNew => scrollers.length < forkMaxDashboardShelves;

  /// The widgets this app draws, in order.
  List<Map<String, dynamic>> get shownWidgets => [
        for (final m in widgets)
          if (_on(m) && forkSupportedWidgetTypes.contains(m['type'])) m,
      ];

  /// Moves a shown shelf past its shown neighbour, [by] -1 (up) or 1 (down).
  /// Hidden shelves keep their place among the others.
  void moveShelf(String id, int by) => _move(scrollers, shownShelves, (m) => m['id'] == id, by);

  /// Moves a shown widget past its shown neighbour, [by] -1 or 1.
  void moveWidget(String type, int by) => _move(widgets, shownWidgets, (m) => m['type'] == type, by);

  static void _move(
    List<Map<String, dynamic>> all,
    List<Map<String, dynamic>> shown,
    bool Function(Map<String, dynamic>) test,
    int by,
  ) {
    final at = shown.indexWhere(test);
    final to = at + by;
    if (at < 0 || to < 0 || to >= shown.length) return;
    final a = all.indexOf(shown[at]);
    final b = all.indexOf(shown[to]);
    all[a] = shown[to];
    all[b] = shown[at];
  }

  /// Takes a shelf off Home. It stays in the list, hidden, so adding it
  /// back keeps its label and settings, as BookOrbit web's switch does.
  void removeShelf(String id) {
    for (final m in scrollers) {
      if (m['id'] == id) m['enabled'] = false;
    }
  }

  /// Takes a widget off Home.
  void removeWidget(String type) {
    for (final m in widgets) {
      if (m['type'] == type) m['enabled'] = false;
    }
  }

  /// What the Add sheet offers: hidden shelves, shelf types not in the list,
  /// and the [smartScopes] (id and name) no shelf shows yet. A hidden shelf
  /// of a Smart Scope that no longer exists is left out, as the web drops it.
  /// New shelves only while the list, hidden ones included, has room, as
  /// on the web; adding one past that would push a hidden shelf out.
  List<ForkShelfChoice> shelfChoices(List<({int id, String name})> smartScopes) {
    final room = _roomForNew;
    final types = {for (final m in scrollers) m['type']};
    final scopes = {for (final m in scrollers) if (m['type'] == 'smart-scope') _scopeId(m['smartScopeId'])};
    final live = {for (final s in smartScopes) s.id};
    return [
      for (final m in scrollers)
        if (!_on(m) && (m['type'] != 'smart-scope' || live.contains(_scopeId(m['smartScopeId']))))
          ForkShelfChoice(
            label: (m['label'] as String?)?.trim().isNotEmpty == true
                ? (m['label'] as String).trim()
                : forkShelfTypeLabels[m['type']] ?? '${m['type']}',
            type: '${m['type']}',
            existingId: m['id'] as String,
          ),
      for (final e in forkShelfTypeLabels.entries)
        if (room && e.key != 'smart-scope' && !types.contains(e.key)) ForkShelfChoice(label: e.value, type: e.key),
      for (final s in smartScopes)
        if (room && !scopes.contains(s.id)) ForkShelfChoice(label: s.name, type: 'smart-scope', smartScopeId: s.id),
    ];
  }

  /// Puts [choice] on Home, at the end of the shown shelves. Returns false
  /// when Home already has BookOrbit's most shelves.
  bool addShelf(ForkShelfChoice choice) {
    if (!canAddShelf) return false;
    Map<String, dynamic> entry;
    if (choice.existingId != null) {
      entry = scrollers.firstWhere((m) => m['id'] == choice.existingId);
      scrollers.remove(entry);
      entry['enabled'] = true;
    } else {
      if (!_roomForNew) return false;
      final maxId = scrollers.fold<int>(0, (n, m) {
        final v = int.tryParse('${m['id']}') ?? 0;
        return v > n ? v : n;
      });
      entry = {
        'id': '${maxId + 1}',
        'type': choice.type,
        'label': choice.label,
        'enabled': true,
        'order': 0,
        'limit': 20,
        'rows': 1,
        if (choice.smartScopeId != null) 'smartScopeId': choice.smartScopeId,
      };
    }
    final shown = shownShelves;
    final at = shown.isEmpty ? 0 : scrollers.indexOf(shown.last) + 1;
    scrollers.insert(at, entry);
    return true;
  }

  /// Widgets this app draws that are not on Home.
  List<String> get widgetChoices => [
        for (final t in forkSupportedWidgetTypes)
          if (!shownWidgets.any((m) => m['type'] == t)) t,
      ];

  /// Puts a widget on Home, after the shown ones.
  void addWidget(String type) {
    final existing = widgets.where((m) => m['type'] == type).firstOrNull;
    if (existing != null) widgets.remove(existing);
    final maxId = widgets.fold<int>(0, (n, m) {
      final v = int.tryParse('${m['id']}') ?? 0;
      return v > n ? v : n;
    });
    final entry = existing ?? {'id': '${maxId + 1}', 'type': type, 'order': 0};
    entry['enabled'] = true;
    final shown = shownWidgets;
    final at = shown.isEmpty ? 0 : widgets.indexOf(shown.last) + 1;
    widgets.insert(at, entry);
  }

  /// The settings patch that saves this layout over [current], the
  /// freshly read settings, keeping every other field of both configs.
  /// Only the parts asked for go in, so a change made elsewhere to the
  /// other part since editing started is kept. Saving the shelves turns on
  /// BookOrbit's "Sync across sessions", which is what makes them show on
  /// Home at all. BookOrbit web keeps only the first eight shelves of the
  /// list, hidden ones included, so the shown shelves go first and hidden
  /// ones past the eighth are dropped.
  Map<String, dynamic> settingsPatch(Map<String, dynamic> current, {bool shelves = true, bool widgets = true}) {
    Map<String, dynamic> map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
    final kept = [...shownShelves, for (final m in scrollers) if (!_on(m)) m].take(forkMaxDashboardShelves);
    return {
      if (shelves)
        'dashboardShelfConfig': {
          ...map(current['dashboardShelfConfig']),
          'syncAcrossSessions': true,
          'scrollers': [
            for (final (i, m) in kept.indexed) {...m, 'order': i + 1},
          ],
        },
      if (widgets)
        'dashboardConfig': {
          ...map(current['dashboardConfig']),
          'widgets': [
            for (final (i, m) in this.widgets.indexed) {...m, 'order': i + 1},
          ],
        },
    };
  }

  /// Whether the shelves differ from [other]'s.
  bool shelvesDiffer(ForkDashboardLayout other) => jsonEncode(scrollers) != jsonEncode(other.scrollers);

  /// Whether the widgets differ from [other]'s.
  bool widgetsDiffer(ForkDashboardLayout other) => jsonEncode(widgets) != jsonEncode(other.widgets);
}
