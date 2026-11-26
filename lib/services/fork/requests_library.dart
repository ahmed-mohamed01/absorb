// Fork-owned: Book requests as a part of the Library, beside the Watchlist
// and the Book Dock, instead of a screen pushed over it. The Library tab
// keeps its real library selected underneath and shows the requests while
// [ForkRequestsLibrary.active]; the floating pills switch between asking
// for a book, the user's requests and (for managers) everyone's. Visited,
// not kept: an app restart opens the library again. See FORK_NOTES.md.

import 'package:flutter/foundation.dart';

/// One of the Requests pills: its label and the request view it shows.
typedef ForkRequestsPill = ({String label, int tab, int? count});

/// Which request view the Library shows, and whether it shows one at all.
class ForkRequestsLibrary extends ChangeNotifier {
  ForkRequestsLibrary();

  static final instance = ForkRequestsLibrary();

  /// The account key [open] and [showsFor] take.
  static String accountOf(String? serverUrl, String? userId) => '${serverUrl ?? ''}|${userId ?? ''}';

  /// The request search.
  static const tabRequest = 0;

  /// The user's own requests.
  static const tabMine = 1;

  /// Everyone's requests, for managers.
  static const tabAll = 2;

  bool _active = false;
  int _tab = tabRequest;
  String _query = '';
  int _queryGen = 0;
  String _account = '';
  bool? _canManage;
  ({int mine, int all})? _totals;
  int _sheetGen = 0;

  /// True while the Library shows the requests in place of a library.
  bool get active => _active;

  /// The request view shown ([tabRequest], [tabMine] or [tabAll]).
  int get tab => _tab == tabAll && _canManage == false ? tabMine : _tab;

  /// The title the request search starts with.
  String get query => _query;

  /// Bumped by every [open] that hands in a query, so the search starts
  /// again with it.
  int get queryGen => _queryGen;

  /// Who was signed in when the requests were opened; another account's
  /// Library shows its library.
  String get account => _account;

  /// Whether the user may see everyone's requests; null until known.
  bool? get canManage => _canManage;

  /// Bumped when the shown view's pill is tapped again, which opens that
  /// view's settings: the request settings, or the list's view and sort.
  int get sheetGen => _sheetGen;

  /// Whether the Library should show the requests for [account].
  bool showsFor(String account) => _active && account == _account;

  /// Shows the requests for [account]: on My requests when [openList], else
  /// on the search, started with [query] when one is given.
  void open({required String account, String query = '', bool openList = false}) {
    final fresh = !_active || account != _account;
    if (account != _account) {
      _canManage = null;
      _totals = null;
    }
    _account = account;
    _active = true;
    _tab = openList ? tabMine : tabRequest;
    final q = query.trim();
    // A query handed in starts that search; a new visit without one starts
    // empty, so an old search (maybe another account's) never comes back.
    if (q.isNotEmpty || (fresh && _query.isNotEmpty)) {
      _query = q;
      _queryGen++;
    }
    notifyListeners();
  }

  /// Back to the library underneath.
  void close() {
    if (!_active) return;
    _active = false;
    notifyListeners();
  }

  /// Shows [tab]; the one already shown opens its settings instead.
  void selectTab(int tab) {
    if (tab == this.tab) {
      _sheetGen++;
    } else {
      _tab = tab;
    }
    notifyListeners();
  }

  /// The request totals for the Mine and All pills, once read.
  void setTotals(String account, ({int mine, int all}) totals) {
    if (account != _account || totals == _totals) return;
    _totals = totals;
    notifyListeners();
  }

  /// What the server says the user may do, once it is read.
  void setCanManage(String account, bool canManage) {
    if (account != _account || canManage == _canManage) return;
    _canManage = canManage;
    notifyListeners();
  }

  /// The pills, All only for managers, with their totals once known.
  List<ForkRequestsPill> get pills => [
        (label: 'Request', tab: tabRequest, count: null),
        (label: 'Mine', tab: tabMine, count: _totals?.mine),
        if (_canManage == true) (label: 'All', tab: tabAll, count: _totals?.all),
      ];
}
