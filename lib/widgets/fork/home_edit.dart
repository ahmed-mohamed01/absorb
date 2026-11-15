// Fork-owned: Customize home, edited in place on the Dashboard Home. While
// editing, every shelf sits in a frame with move up, move down and remove
// on its heading row, Add shelf follows the last one, the widget strip gets
// its own controls (dashboard_widgets.dart) and the corner buttons turn into
// Cancel and Done (home_menu.dart). Done saves the shelves and widgets to
// the account's BookOrbit Dashboard settings (the web shows the same) and
// the strip's hide switch and the shelf cards' look (cover size, titles,
// authors; the Cards box under Add shelf) on this device. The look shows
// live while editing and goes back on Cancel. Home's shelf loop goes through
// `forkEditableShelves` (one line in home_screen.dart). New text is plain
// constants. See FORK_NOTES.md.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../services/api_service.dart';
import '../../services/fork/dashboard_layout_model.dart';
import '../../services/fork/dashboard_widgets_model.dart';
import '../../services/fork/home_prefs.dart';
import '../../services/user_account_service.dart';
import '../../utils/desktop_workspace.dart';
import '../overlay_toast.dart';
import 'dashboard_home.dart';
import 'shelf_sheet_frame.dart';

/// The icon for each shelf type.
const forkShelfIcons = {
  'continue-listening': Icons.play_circle_outline_rounded,
  'continue-reading': Icons.menu_book_rounded,
  'recently-added': Icons.new_releases_outlined,
  'random': Icons.explore_outlined,
  'up-next-in-series': Icons.auto_stories_rounded,
  'want-to-read': Icons.bookmark_add_outlined,
  'smart-scope': Icons.filter_alt_outlined,
};

/// The name and icon of each widget the app draws.
const forkWidgetNames = {
  forkWidgetCurrentlyReading: ('Currently Reading', Icons.menu_book_rounded),
  forkWidgetReadingStreak: ('Reading Streak', Icons.local_fire_department_rounded),
  forkWidgetReadingRhythm: ('Reading Rhythm', Icons.monitor_heart_outlined),
  forkWidgetReadingGoal: ('Reading Goal', Icons.track_changes_rounded),
};

/// Home's edit mode: the layout being edited and whether it is saving.
class ForkHomeEdit extends ChangeNotifier {
  ForkHomeEdit._();

  /// The one edit mode (Home is one screen).
  static final instance = ForkHomeEdit._();

  ForkDashboardLayout? _draft;
  ForkDashboardLayout? _start;
  ForkHomeLook? _startLook;

  /// The account whose look is held while editing (`ForkHomePrefs.holdLookFor`).
  String? _lookScope;

  /// The server and user being edited, so a draft never reaches another
  /// account (`_who`).
  String? _account;

  /// Reloads the widget strip and waits for it, set by the strip
  /// (dashboard_widgets.dart) while it is on screen. Done waits for it
  /// before the frames go, so the strip never shows the old widgets.
  Future<void> Function()? reloadWidgets;
  List<({int id, String name})> _scopes = const [];
  bool _saving = false;
  bool _starting = false;

  /// Whether Home is being edited.
  bool get editing => _draft != null;

  /// Whether Done is saving.
  bool get saving => _saving;

  /// The layout being edited, while editing.
  ForkDashboardLayout? get draft => _draft;

  /// Whether the widget of [type] was on Home when editing started.
  bool shownAtStart(String type) => _start?.shownWidgets.any((m) => m['type'] == type) ?? false;

  /// Shelf ids that were on Home when editing started.
  Set<String> get _startShown => {for (final m in _start?.shownShelves ?? const []) '${m['id']}'};

  static String _snapshot(ForkDashboardLayout l) => jsonEncode([l.scrollers, l.widgets, l.hideWidgets]);

  bool get _dirty =>
      _draft != null && (_snapshot(_draft!) != _snapshot(_start!) || ForkHomePrefs.look.value != _startLook);

  static String _who(BuildContext context) {
    final auth = context.read<AuthProvider>();
    // The scope key tells apart stored accounts whose user id is unknown.
    return '${auth.serverUrl}|${auth.userId}|${UserAccountService().activeScopeKey}';
  }

  /// Leaves edit mode when Home now belongs to another account than the one
  /// being edited (the user switched in Settings mid-edit) or shows a
  /// library instead of the Dashboard. Home's corner buttons call it on
  /// every change of either.
  void checkAccount(BuildContext context) {
    if (_draft == null || _saving) return;
    if (_account != _who(context) || !context.read<LibraryProvider>().homeDashboard) _end();
  }

  /// Reads the layout and starts editing; says so when the read fails.
  Future<void> start(BuildContext context) async {
    if (editing || _starting) return;
    final api = context.read<AuthProvider>().apiService;
    if (api is! BookOrbitApiService) return;
    final who = _who(context);
    _starting = true;
    ({ForkDashboardLayout layout, List<({int id, String name})> scopes})? read;
    try {
      await ForkHomePrefs.load();
      read = await api.forkReadDashboardLayout(hideWidgets: ForkHomePrefs.hideWidgets.value);
    } finally {
      _starting = false;
    }
    // Switched account or to a library's Home while reading: that layout
    // is not this Home's.
    if (!context.mounted || _who(context) != who || !context.read<LibraryProvider>().homeDashboard) return;
    if (read == null) {
      if (context.mounted) {
        showOverlayToast(context, "Couldn't load your Dashboard. Try again.", icon: Icons.error_outline_rounded);
      }
      return;
    }
    _start = read.layout;
    _draft = read.layout.copy();
    _startLook = ForkHomePrefs.look.value;
    _lookScope = UserAccountService().activeScopeKey;
    ForkHomePrefs.holdLookFor = _lookScope;
    _scopes = read.scopes;
    _account = who;
    notifyListeners();
  }

  /// Applies [change] to the draft.
  void edit(void Function(ForkDashboardLayout draft) change) {
    final d = _draft;
    if (d == null || _saving) return;
    change(d);
    notifyListeners();
  }

  /// Shows the shelf cards with [look] while editing; Done saves it.
  void setLook(ForkHomeLook look) {
    if (_draft == null || _saving) return;
    ForkHomePrefs.look.value = look;
  }

  /// Leaves edit mode without saving, asking first when something changed.
  Future<void> cancel(BuildContext context) async {
    if (_saving) return;
    if (_dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Discard changes?'),
          content: const Text('Your Home stays as it was.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Discard')),
          ],
        ),
      );
      if (discard != true) return;
    }
    _end();
  }

  void _end() {
    _draft = null;
    _start = null;
    _account = null;
    _saving = false;
    // Back to the saved look while the edited account is still signed in;
    // another account already loaded its own (`ForkHomePrefs.load`).
    final same = _lookScope == UserAccountService().activeScopeKey;
    if (_startLook != null && same) ForkHomePrefs.look.value = _startLook!;
    _startLook = null;
    _lookScope = null;
    ForkHomePrefs.holdLookFor = null;
    if (!same) ForkHomePrefs.load();
    notifyListeners();
  }

  /// Saves what changed, waits for Home to show it, then leaves edit mode.
  Future<void> save(BuildContext context) async {
    final draft = _draft;
    final start = _start;
    if (draft == null || start == null || _saving) return;
    final api = context.read<AuthProvider>().apiService;
    if (api is! BookOrbitApiService || _who(context) != _account) {
      // Signed out or another account: this draft has nowhere to go.
      _end();
      showOverlayToast(context, 'Home changed account, so the edit was dropped.', icon: Icons.info_outline_rounded);
      return;
    }
    final library = context.read<LibraryProvider>();
    final shelves = draft.shelvesDiffer(start);
    final widgets = draft.widgetsDiffer(start);
    _saving = true;
    notifyListeners();
    try {
      final ok = !(shelves || widgets) || await api.forkSaveDashboardLayout(draft, shelves: shelves, widgets: widgets);
      if (!ok) {
        _saving = false;
        notifyListeners();
        if (context.mounted) {
          showOverlayToast(context, "Couldn't save your Home. Try again.", icon: Icons.error_outline_rounded);
        }
        return;
      }
      // The hide switch is per account: skip it if the account changed
      // while saving.
      if (context.mounted && _who(context) == _account) {
        await ForkHomePrefs.setHideWidgets(draft.hideWidgets);
        _startLook = ForkHomePrefs.look.value;
        await ForkHomePrefs.setLook(_startLook!);
      }
      // The new shelves and widgets are in before the frames go, so nothing
      // jumps twice.
      if (shelves) await library.refresh();
      if (widgets) await reloadWidgets?.call();
    } finally {
      if (_saving) _end();
    }
  }

  /// Opens the Add shelf sheet.
  Future<void> addShelf(BuildContext context) async {
    final draft = _draft;
    if (draft == null) return;
    final choices = draft.shelfChoices(_scopes);
    (ForkShelfChoice, String, IconData) row(ForkShelfChoice c) =>
        (c, c.label, forkShelfIcons[c.type] ?? Icons.album_outlined);
    final hidden = [
      for (final c in choices)
        if (c.existingId != null) row(c),
    ];
    final fresh = [
      for (final c in choices)
        if (c.existingId == null && c.type != 'smart-scope') row(c),
    ];
    final scopes = [
      for (final c in choices)
        if (c.existingId == null && c.type == 'smart-scope') row(c),
    ];
    final picked = await forkPickSheet<ForkShelfChoice>(
      context,
      icon: Icons.add_rounded,
      title: 'Add shelf',
      trailing: '${draft.shownShelves.length} of $forkMaxDashboardShelves',
      groups: [
        if (hidden.isNotEmpty) ('Hidden', hidden),
        if (fresh.isNotEmpty) ('New', fresh),
        if (scopes.isNotEmpty) ('Smart Scopes', scopes),
      ],
    );
    if (picked != null) edit((d) => d.addShelf(picked));
  }

  /// Opens the Add widget sheet.
  Future<void> addWidget(BuildContext context) async {
    final draft = _draft;
    if (draft == null) return;
    final type = await forkPickSheet<String>(
      context,
      icon: Icons.add_rounded,
      title: 'Add widget',
      groups: [
        (null, [for (final t in draft.widgetChoices) (t, forkWidgetNames[t]!.$1, forkWidgetNames[t]!.$2)]),
      ],
    );
    if (type != null) edit((d) => d.addWidget(type));
  }
}

/// For the shell's back handling on Home: cancels Customize home and says
/// true while it is editing, so back does not also offer to exit.
bool forkHomeEditBack(BuildContext context) {
  final edit = ForkHomeEdit.instance;
  if (!edit.editing) return false;
  edit.cancel(context);
  return true;
}

/// Home's shelves. Outside edit mode exactly what [build] makes of each of
/// [sections]; in edit mode the shown shelves in the draft's order, each in
/// a frame with its controls, then Add shelf. [sections] are Home's shelves
/// and [build] is Home's own shelf builder.
List<Widget> forkEditableShelves(
  List<Map<String, dynamic>> sections,
  Iterable<Widget> Function(Map<String, dynamic> section) build,
) {
  final edit = ForkHomeEdit.instance;
  return [
    ListenableBuilder(
      listenable: _shelvesListenable,
      builder: (context, _) {
        final draft = edit.draft;
        if (draft == null || !context.read<LibraryProvider>().homeDashboard) {
          return SliverMainAxisGroup(slivers: [for (final s in sections) ...build(s)]);
        }
        final byId = {for (final s in sections) '${s['id']}': s};
        final shown = draft.shownShelves;
        final startShown = edit._startShown;
        return SliverMainAxisGroup(
          slivers: [
            for (final (i, shelf) in shown.indexed)
              SliverToBoxAdapter(
                key: ValueKey('fork-edit-${shelf['id']}'),
                child: _ShelfFrame(
                  shelf: shelf,
                  content: [
                    for (final w
                        in byId[_sectionId(shelf)] == null ? const <Widget>[] : build(byId[_sectionId(shelf)]!))
                      if (w is SliverToBoxAdapter && w.child != null) w.child!,
                  ],
                  isNew: !startShown.contains('${shelf['id']}'),
                  onUp: i == 0 ? null : () => edit.edit((d) => d.moveShelf('${shelf['id']}', -1)),
                  onDown: i == shown.length - 1 ? null : () => edit.edit((d) => d.moveShelf('${shelf['id']}', 1)),
                  onRemove: () => edit.edit((d) => d.removeShelf('${shelf['id']}')),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: _AddShelfButton(full: !draft.canAddShelf, onTap: () => edit.addShelf(context)),
              ),
            ),
            // Desktop shelves keep upstream's cards, so the look has no say there.
            if (!isDesktopWorkspace(context))
              SliverToBoxAdapter(
                child: _CardsBox(look: ForkHomePrefs.look.value, onChanged: edit.setLook),
              ),
          ],
        );
      },
    ),
  ];
}

/// What Home's shelves rebuild on: edit mode and the cards' look.
final _shelvesListenable = Listenable.merge([ForkHomeEdit.instance, ForkHomePrefs.look]);

String _sectionId(Map<String, dynamic> s) => ForkScrollerConfig.sectionId(
  ForkScrollerConfig(
    id: '${s['id']}',
    type: '${s['type']}',
    label: '',
    smartScopeId: s['smartScopeId'] is num ? (s['smartScopeId'] as num).toInt() : null,
  ),
);

String _shelfLabel(Map<String, dynamic> s) {
  final label = (s['label'] as String?)?.trim();
  return label != null && label.isNotEmpty ? label : forkShelfTypeLabels[s['type']] ?? '${s['type']}';
}

/// The theme's card corner (the Themes sheet's Corners, or upstream's cards
/// on the Absorb look), so Customize home's boxes round like the rest.
double forkCornerRadius(BuildContext context) {
  final shape = Theme.of(context).cardTheme.shape;
  if (shape is RoundedRectangleBorder) {
    final r = shape.borderRadius.resolve(Directionality.of(context)).topLeft.x;
    if (r.isFinite) return r;
  }
  return 12;
}

/// The corner of small controls, as the Themes sheet's own controls take it.
double forkControlRadius(BuildContext context) => forkCornerRadius(context).clamp(2.0, 8.0);

/// The frame an edited part of Home sits in: the widget cards' accent
/// hairline, rounded a step past the cards it holds.
BoxDecoration forkEditFrame(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(forkCornerRadius(context) + 4),
    border: Border.all(color: cs.primary.withValues(alpha: 0.35)),
    color: cs.primary.withValues(alpha: 0.03),
  );
}

/// A shelf in edit mode: Home's own shelf, not tappable, in a frame with the
/// controls on its heading row. A shelf Home has nothing for gets its title
/// and a line instead.
class _ShelfFrame extends StatelessWidget {
  final Map<String, dynamic> shelf;
  final List<Widget> content;
  final bool isNew;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final VoidCallback onRemove;

  const _ShelfFrame({
    required this.shelf,
    required this.content,
    required this.isNew,
    required this.onUp,
    required this.onDown,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final heading = forkShelfHeading(context, dashboard: true); // as Home's shelves
    final Widget body = content.isNotEmpty
        ? IgnorePointer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: content,
            ),
          )
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      forkShelfIcons[shelf['type']] ?? Icons.album_outlined,
                      size: heading?.iconSize ?? 22,
                      color: heading?.iconColor ?? cs.primary,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        _shelfLabel(shelf),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: heading?.style ?? tt.titleLarge,
                      ),
                    ),
                    const SizedBox(width: 132),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  isNew ? 'Shows after you save' : 'Nothing on this shelf right now',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          );
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 10, 8, 0),
      decoration: forkEditFrame(context),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 8), child: body),
          Positioned(
            top: content.isNotEmpty ? 18 : 12,
            right: 8,
            child: ForkEditControls(onUp: onUp, onDown: onDown, onRemove: onRemove),
          ),
        ],
      ),
    );
  }
}

class _AddShelfButton extends StatelessWidget {
  final bool full;
  final VoidCallback onTap;
  const _AddShelfButton({required this.full, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: full ? null : onTap,
      icon: const Icon(Icons.add_rounded),
      label: Text(full ? 'Home holds up to $forkMaxDashboardShelves shelves' : 'Add shelf'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        side: BorderSide(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.35)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(forkCornerRadius(context))),
      ),
    );
  }
}

/// The Cards box under Add shelf: the shelf cards' cover size and whether
/// they show titles and authors.
class _CardsBox extends StatelessWidget {
  final ForkHomeLook look;
  final ValueChanged<ForkHomeLook> onChanged;
  const _CardsBox({required this.look, required this.onChanged});

  static const _sizes = {'small': 'Small', 'medium': 'Medium', 'large': 'Large'};

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final heading = forkShelfHeading(context, dashboard: true);
    final radius = forkControlRadius(context);
    Widget toggle(String label, bool value, ValueChanged<bool> set) => SwitchListTile(
      title: Text(label),
      value: value,
      onChanged: set,
      dense: true,
      contentPadding: EdgeInsets.zero,
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 16, 8, 0),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: forkEditFrame(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.photo_size_select_large_rounded, size: heading?.iconSize ?? 22, color: heading?.iconColor ?? cs.primary),
              const SizedBox(width: 10),
              Text('Cards', style: heading?.style ?? tt.titleLarge),
            ],
          ),
          const SizedBox(height: 14),
          Text('Cover size', style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 8),
          // A grey track with a raised, neutral selected segment, as the
          // Match view's tabs.
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(radius + 2),
            ),
            child: Row(
              children: [
                for (final e in _sizes.entries)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: e.key == look.coverSize,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChanged((coverSize: e.key, titles: look.titles, authors: look.authors)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: e.key == look.coverSize ? cs.surfaceContainerHighest : Colors.transparent,
                            borderRadius: BorderRadius.circular(radius),
                            border: Border.all(color: e.key == look.coverSize ? cs.outlineVariant : Colors.transparent),
                          ),
                          child: Text(
                            e.value,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: e.key == look.coverSize ? cs.onSurface : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          toggle('Titles', look.titles, (v) => onChanged((coverSize: look.coverSize, titles: v, authors: look.authors))),
          toggle('Authors', look.authors, (v) => onChanged((coverSize: look.coverSize, titles: look.titles, authors: v))),
        ],
      ),
    );
  }
}

/// Move up, move down and remove in one bordered strip, on the surface
/// colour so it reads over a shelf's heading.
class ForkEditControls extends StatelessWidget {
  /// Moves the item up (or left), or null at the start.
  final VoidCallback? onUp;

  /// Moves the item down (or right), or null at the end.
  final VoidCallback? onDown;

  /// Takes the item off Home.
  final VoidCallback? onRemove;

  /// Whether the moves point sideways, for the widget strip.
  final bool sideways;

  /// Creates the controls.
  const ForkEditControls({super.key, this.onUp, this.onDown, this.onRemove, this.sideways = false});

  @override
  Widget build(BuildContext context) {
    return ForkEditPill(
      children: [
        forkEditIcon(
          sideways ? Icons.arrow_back_rounded : Icons.arrow_upward_rounded,
          sideways ? 'Move left' : 'Move up',
          onUp,
        ),
        forkEditIcon(
          sideways ? Icons.arrow_forward_rounded : Icons.arrow_downward_rounded,
          sideways ? 'Move right' : 'Move down',
          onDown,
        ),
        forkEditIcon(Icons.delete_outline_rounded, 'Remove', onRemove),
      ],
    );
  }
}

/// A bordered strip of edit buttons.
class ForkEditPill extends StatelessWidget {
  /// The buttons, from [forkEditIcon].
  final List<Widget> children;

  /// Creates the strip.
  const ForkEditPill({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(forkControlRadius(context)),
        side: BorderSide(color: cs.onSurface.withValues(alpha: 0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// One edit button.
Widget forkEditIcon(IconData icon, String tooltip, VoidCallback? onTap) => Builder(
  builder: (context) => IconButton(
    onPressed: onTap,
    tooltip: tooltip,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    icon: Icon(icon, size: 20),
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints(minWidth: 42, minHeight: 38),
    padding: EdgeInsets.zero,
  ),
);

/// A sheet of grouped choices, in the same sheet as a Home shelf's;
/// returns the one picked.
Future<T?> forkPickSheet<T>(
  BuildContext context, {
  required IconData icon,
  required String title,
  String? trailing,
  required List<(String?, List<(T, String, IconData)>)> groups,
}) {
  return forkShowShelfSheet<T>(context, (ctx, scrollController) {
    final cs = Theme.of(ctx).colorScheme;
    final tt = Theme.of(ctx).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ForkSheetHeader(
          icon: icon,
          title: title,
          trailing: trailing == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(trailing, style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                ),
        ),
        Expanded(
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(0, 4, 0, 24),
            children: [
              if (groups.every((g) => g.$2.isEmpty))
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'Everything is already on Home.',
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              for (final g in groups) ...[
                if (g.$1 != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
                    child: Text(g.$1!, style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                  ),
                for (final item in g.$2)
                  ListTile(
                    leading: Icon(item.$3, color: cs.onSurfaceVariant),
                    title: Text(item.$2),
                    trailing: Icon(Icons.add_rounded, color: cs.primary),
                    onTap: () => Navigator.pop(ctx, item.$1),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  });
}
