// Fork-owned: the Theme page (Settings > Appearance > Theme), BookOrbit's
// theme pickers plus ready-made themes, and its row in Appearance. Changes
// apply at once and go to the account's BookOrbit theme (theme_store.dart).
// New text is plain constants (FORK_NOTES rule 4). See FORK_NOTES.md.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../main.dart' show flatNotifier;
import '../../../services/fork/theme/bo_palette.dart';
import '../../../services/fork/theme/bo_theme.dart';
import '../../../services/fork/theme/theme_store.dart';
import 'backdrop.dart';

/// The Theme row in Appearance, where upstream's App colour picker was.
class ForkThemeSettingsTile extends StatelessWidget {
  const ForkThemeSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: Listenable.merge([ForkTheme.notifier, ForkTheme.saved]),
      builder: (context, _) {
        final s = ForkTheme.notifier.value;
        final name = s.template?.name ?? ForkTheme.wornSaved?.name;
        final accent = s.fromCover ? 'From cover' : s.prefs.accentPreset.label;
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          leading: Icon(Icons.palette_outlined, color: cs.primary),
          title: const Text('Theme'),
          subtitle: Text(
            s.absorbLook ? 'Absorb' : name ?? '${s.prefs.isNostalgia ? 'Nostalgia' : 'BookOrbit'} · $accent',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          trailing: Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant.withValues(alpha: 0.5)),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ForkThemeScreen())),
        );
      },
    );
  }
}

class ForkThemeScreen extends StatelessWidget {
  const ForkThemeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([ForkTheme.notifier, ForkTheme.saved]),
      builder: (context, _) {
        final s = ForkTheme.notifier.value;
        final current = s.template;
        final worn = current == null ? ForkTheme.wornSaved : null;
        return _BackdropPage(
          title: 'Theme',
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              const _SyncCard(),
              _Section(
                'Theme',
                trailing: s.absorbLook ? 'Absorb' : current?.name ?? worn?.name ?? 'Custom',
                note: s.absorbLook
                    ? 'Absorb\'s own look. Set its colour under Color source in Appearance.'
                    : current?.description ??
                          (worn != null ? 'Saved on this device.' : 'Your own accent, surface and background.'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _AbsorbTile(selected: s.absorbLook),
                    const SizedBox(height: 12),
                    _ThemeGrid(state: s, saved: ForkTheme.saved.value, worn: worn),
                    if (ForkTheme.saved.value.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Press and hold a saved theme to rename or delete it.',
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              _Section(
                'Mode',
                // As Appearance's own picker orders and names them.
                child: _Segments<String>(
                  value: s.prefs.theme,
                  options: const {'dark': 'Dark', 'light': 'Light', 'system': 'Auto'},
                  onChanged: (v) => ForkTheme.update((p) => p.copyWith(theme: v), mode: true),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A settings page with the theme's backdrop behind its app bar too, so the
/// top glow starts at the top of the screen instead of under the title.
class _BackdropPage extends StatelessWidget {
  final String title;
  final Widget child;
  const _BackdropPage({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final backdrop = forkBackdrop(context);
    final page = Scaffold(
      backgroundColor: backdrop == null ? null : Colors.transparent,
      appBar: AppBar(
        title: Text(title),
        backgroundColor: backdrop == null ? null : Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: child,
    );
    return backdrop == null ? page : DecoratedBox(decoration: backdrop, child: page);
  }
}

/// Custom: every BookOrbit theme picker, opened from the ninth tile.
class ForkCustomThemeScreen extends StatelessWidget {
  const ForkCustomThemeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([ForkTheme.notifier, ForkTheme.saved]),
      builder: (context, _) => _customPage(ForkTheme.notifier.value),
    );
  }

  Widget _customPage(ForkThemeState s) => _BackdropPage(
    title: 'Custom theme',
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        if (s.absorbLook)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _Notice('The Absorb theme is in use. Pick anything below to switch to a BookOrbit theme.'),
          ),
        _Section(
          'Style',
          note: s.prefs.isNostalgia
              ? 'Plain grounds, the phone\'s own font and a soft glow.'
              : 'Accent-tinted surfaces, BookOrbit\'s fonts and a background pattern.',
          child: _Segments<String>(
            value: s.prefs.style,
            options: const {boStyleBookOrbit: 'BookOrbit', boStyleNostalgia: 'Nostalgia'},
            onChanged: (v) => ForkTheme.update((p) => p.copyWith(style: v)),
          ),
        ),
        _Section(
          'Accent',
          trailing: s.fromCover ? 'From cover' : s.prefs.accentPreset.label,
          child: _Accents(state: s),
        ),
        if (s.prefs.isNostalgia)
          _Section(
            'Surface',
            trailing: s.prefs.surface.label,
            child: _Surfaces(prefs: s.prefs),
          )
        else ...[
          _Section(
            'Background',
            trailing: boLabel(s.pickedBackground),
            note: s.pickedBackground == 'topo' ? 'Topo only shows in Absorb. BookOrbit shows Vinyl.' : null,
            child: _Backgrounds(state: s),
          ),
          _Section(
            'Surface brightness',
            note: 'Lifts the dark grounds and cards.',
            child: _Slider(
              name: 'Surface brightness',
              value: s.prefs.brightness,
              max: 100,
              onChanged: (v) => ForkTheme.update((p) => p.copyWith(brightness: v), reveal: false),
            ),
          ),
        ],
        _Section(
          'Top glow',
          note: 'How far the glow reaches down the page. Far left turns it off.',
          child: _Slider(
            name: 'Top glow',
            value: s.prefs.glowReach,
            max: boGlowReachMax,
            zeroLabel: 'Off',
            onChanged: (v) => ForkTheme.update((p) => p.copyWith(glowReach: v), reveal: false),
          ),
        ),
        _Section(
          'Corners',
          // BookOrbit's Round is a hair rounder than Rounded; it shows as Rounded.
          child: _Segments<String>(
            value: s.prefs.radius == 'pill' ? 'rounded' : s.prefs.radius,
            options: const {'sharp': 'Sharp', 'default': 'Default', 'rounded': 'Rounded'},
            onChanged: (v) => ForkTheme.update((p) => p.copyWith(radius: v)),
          ),
        ),
        _SaveTheme(state: s),
      ],
    ),
  );
}

class _SyncCard extends StatelessWidget {
  const _SyncCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    // The switch is the theme's own state, the note the sync's: rebuild on both.
    return ListenableBuilder(
      listenable: Listenable.merge([ForkTheme.status, ForkTheme.notifier]),
      builder: (context, _) {
        final status = ForkTheme.status.value;
        if (status == ForkThemeSyncStatus.offServer) return const SizedBox.shrink();
        final follow = ForkTheme.notifier.value.followBookOrbit;
        final note = !follow
            ? 'This device keeps its own theme. Your BookOrbit theme won\'t change.'
            : switch (status) {
                ForkThemeSyncStatus.synced ||
                ForkThemeSyncStatus.offServer => 'Changes here or in BookOrbit show in both.',
                ForkThemeSyncStatus.working => 'Syncing with BookOrbit…',
                ForkThemeSyncStatus.accountDeviceOnly =>
                  'BookOrbit keeps its theme per device. To sync, choose My account in BookOrbit\'s Settings › Display › Theme.',
                ForkThemeSyncStatus.failed =>
                  'Couldn\'t reach BookOrbit. It tries again when you come back to the app.',
              };
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Sync with BookOrbit'),
                  subtitle: Text(note, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  value: follow,
                  onChanged: ForkTheme.setFollowBookOrbit,
                ),
                // Always there while syncing, so the card keeps its height.
                if (follow)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      child: TextButton(
                        onPressed: status == ForkThemeSyncStatus.working ? null : ForkThemeSync.syncNow,
                        child: const Text('Check again'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String? trailing;
  final String? note;
  final Widget child;
  const _Section(this.title, {required this.child, this.trailing, this.note});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  style: tt.labelMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              if (trailing != null) Text(trailing!, style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 4),
            Text(note!, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ],
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _Segments<T> extends StatelessWidget {
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  const _Segments({required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<T>(
        showSelectedIcon: false,
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          // Rounded rectangles in the theme's corners, never a pill.
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(_controlRadius()))),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? cs.primary : null,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? cs.onPrimary : cs.onSurface,
          ),
          side: WidgetStatePropertyAll(BorderSide(color: cs.outlineVariant)),
        ),
        segments: [
          for (final e in options.entries)
            ButtonSegment(
              value: e.key,
              label: FittedBox(fit: BoxFit.scaleDown, child: Text(e.value, maxLines: 1)),
            ),
        ],
        selected: {value},
        onSelectionChanged: (v) => onChanged(v.first),
      ),
    );
  }
}

/// A whole-number slider with its value beside it. While dragging, the theme
/// is changed at most every 100 ms (each change rebuilds the app), and once
/// more on letting go.
class _Slider extends StatefulWidget {
  final String name;
  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  /// Shown instead of 0%.
  final String? zeroLabel;
  const _Slider({required this.name, required this.value, required this.max, required this.onChanged, this.zeroLabel});

  @override
  State<_Slider> createState() => _SliderState();
}

class _SliderState extends State<_Slider> {
  int? _dragging;
  Timer? _throttle;

  @override
  void dispose() {
    _throttle?.cancel();
    super.dispose();
  }

  void _commit() {
    _throttle = null;
    final v = _dragging;
    if (v != null && v != widget.value) widget.onChanged(v);
  }

  String _label(int v) => v == 0 && widget.zeroLabel != null ? widget.zeroLabel! : '$v%';

  @override
  Widget build(BuildContext context) {
    final value = _dragging ?? widget.value;
    return Row(
      children: [
        Expanded(
          child: Slider(
            value: value.toDouble(),
            max: widget.max.toDouble(),
            semanticFormatterCallback: (v) => '${widget.name} ${_label(v.round())}',
            onChanged: (v) {
              setState(() => _dragging = v.round());
              _throttle ??= Timer(const Duration(milliseconds: 100), _commit);
            },
            onChangeEnd: (v) {
              _throttle?.cancel();
              _dragging = v.round();
              _commit();
              setState(() => _dragging = null);
            },
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            _label(value),
            textAlign: TextAlign.end,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
      ],
    );
  }
}

Brightness _brightness(BuildContext context) => Theme.of(context).brightness;

/// The corners of the page's own controls: the theme's, kept small.
double _controlRadius() => BoPalette.radiusFor(ForkTheme.prefs.radius).clamp(2.0, 8.0);

/// A line of information above a page's sections.
class _Notice extends StatelessWidget {
  final String text;
  const _Notice(this.text);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, size: 18, color: cs.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ),
      ],
    );
  }
}

/// A selectable tile with a ring when chosen, in the theme's corner size.
class _Pick extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final String semantics;
  final VoidCallback? onLongPress;

  /// Room around the tile that still takes taps (small swatches).
  final double hitPadding;
  const _Pick({
    required this.selected,
    required this.onTap,
    required this.child,
    required this.semantics,
    this.onLongPress,
    this.hitPadding = 0,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final r = _controlRadius();
    return Semantics(
      button: true,
      selected: selected,
      label: semantics,
      onTap: onTap,
      onLongPress: onLongPress,
      onLongPressHint: onLongPress == null ? null : 'rename or delete',
      // Passes the cell's own constraints on, as a plain tile would get them.
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Padding(
            padding: EdgeInsets.all(hitPadding),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(r + 2),
                border: Border.all(color: selected ? cs.primary : Colors.transparent, width: 2),
              ),
              child: ClipRRect(borderRadius: BorderRadius.circular(r), child: child),
            ),
          ),
          // Over the preview, so the press shows on it; the whole cell takes taps.
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(r + 2),
                excludeFromSemantics: true,
                onTap: onTap,
                onLongPress: onLongPress,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Absorb theme: upstream Absorb's own look, drawn in its own colours.
class _AbsorbTile extends StatelessWidget {
  final bool selected;
  const _AbsorbTile({required this.selected});

  @override
  Widget build(BuildContext context) {
    final b = _brightness(context);
    final cs = ForkTheme.upstreamScheme(b) ?? Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dark = b == Brightness.dark;
    return _Pick(
      selected: selected,
      semantics: 'Absorb theme',
      onTap: ForkTheme.useAbsorbLook,
      child: SizedBox(
        height: 64,
        child: DecoratedBox(
          // Upstream's glow: the app colour fading down into the ground.
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.alphaBlend(cs.primary.withValues(alpha: dark ? 0.32 : 0.22), cs.surface),
                cs.surface,
              ],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(4)),
                  alignment: Alignment.bottomLeft,
                  child: Container(
                    height: 8,
                    width: 18,
                    decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Absorb',
                        style: tt.labelLarge?.copyWith(
                          color: cs.onSurface,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Absorb\'s own colours, glow and type',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The eight themes, the saved ones and Custom, three to a row.
class _ThemeGrid extends StatelessWidget {
  final ForkThemeState state;
  final List<ForkSavedTheme> saved;
  final ForkSavedTheme? worn;
  const _ThemeGrid({required this.state, this.saved = const [], this.worn});

  @override
  Widget build(BuildContext context) {
    final b = _brightness(context);
    final flat = flatNotifier.value;
    final current = state.template;
    final custom = ForkTheme.paletteFor(b);
    Widget tile(
      String name,
      Widget preview, {
      required bool selected,
      required VoidCallback onTap,
      VoidCallback? onLongPress,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Pick(
          selected: selected,
          semantics: '$name theme',
          onTap: onTap,
          onLongPress: onLongPress,
          child: SizedBox(height: 84, child: preview),
        ),
        const SizedBox(height: 6),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.labelLarge?.copyWith(fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
        ),
      ],
    );
    // The tile is the 84 px preview in its 4 px ring, a gap and one label line,
    // sized from the text scale so large text never clips it.
    final label = MediaQuery.textScalerOf(context).scale(20);
    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 12,
        crossAxisSpacing: 10,
        mainAxisExtent: 84 + 8 + 6 + label + 2,
      ),
      children: [
        for (final t in boThemeTemplates)
          Builder(
            builder: (context) {
              final prefs = t.applyTo(state.prefs);
              return tile(
                t.name,
                _MiniScreen(
                  palette: BoPalette.resolve(prefs, b, flat: flat),
                  prefs: prefs,
                ),
                selected: current == t,
                onTap: () => ForkTheme.applyTemplate(t),
              );
            },
          ),
        for (final t in saved)
          Builder(
            builder: (context) {
              final worn = t.stateWith(state.prefs);
              return tile(
                t.name,
                _MiniScreen(
                  palette: BoPalette.resolve(worn.prefs, b, flat: flat),
                  prefs: worn.prefs,
                  pattern: worn.background,
                ),
                selected: identical(t, this.worn),
                onTap: () => ForkTheme.applySaved(t),
                onLongPress: () => _savedActions(context, t),
              );
            },
          ),
        tile(
          'Custom',
          Stack(
            fit: StackFit.expand,
            children: [
              _MiniScreen(palette: custom, prefs: state.prefs, pattern: state.background),
              Align(
                alignment: Alignment.topRight,
                child: Container(
                  margin: const EdgeInsets.all(6),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: custom.primary, borderRadius: BorderRadius.circular(4)),
                  child: Icon(Icons.tune_rounded, size: 14, color: custom.onPrimary),
                ),
              ),
            ],
          ),
          selected: current == null && worn == null && !state.absorbLook,
          onTap: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ForkCustomThemeScreen())),
        ),
      ],
    );
  }
}

enum _SavedAction { rename, delete }

/// Rename or delete a saved theme (a long press on its tile).
Future<void> _savedActions(BuildContext context, ForkSavedTheme t) async {
  final action = await showModalBottomSheet<_SavedAction>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: Text(t.name, style: Theme.of(context).textTheme.titleMedium)),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Rename'),
            onTap: () => Navigator.pop(context, _SavedAction.rename),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Delete'),
            onTap: () => Navigator.pop(context, _SavedAction.delete),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || action == null) return;
  switch (action) {
    case _SavedAction.rename:
      final name = await _askName(context, title: 'Rename theme', initial: t.name, action: 'Rename');
      if (name != null) ForkTheme.renameSaved(t, name);
    case _SavedAction.delete:
      final index = ForkTheme.saved.value.indexOf(t);
      ForkTheme.deleteSaved(t);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Deleted ${t.name}'),
            action: SnackBarAction(label: 'Undo', onPressed: () => ForkTheme.restoreSaved(t, index)),
          ),
        );
  }
}

/// Asks for a saved theme's name; null when cancelled.
Future<String?> _askName(
  BuildContext context, {
  required String title,
  required String initial,
  required String action,
}) => showDialog<String>(
  context: context,
  builder: (context) => _NameDialog(title: title, initial: initial, action: action),
);

class _NameDialog extends StatefulWidget {
  final String title, initial, action;
  const _NameDialog({required this.title, required this.initial, required this.action});

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  // Owned here, so it lives until the dialog has finished closing.
  late final _field = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _done() {
    final name = _field.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _field,
      autofocus: true,
      maxLength: 24,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Name'),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      ListenableBuilder(
        listenable: _field,
        builder: (context, _) =>
            TextButton(onPressed: _field.text.trim().isEmpty ? null : _done, child: Text(widget.action)),
      ),
    ],
  );
}

/// The Custom page's last section: keep this look as a tile.
class _SaveTheme extends StatelessWidget {
  final ForkThemeState state;
  const _SaveTheme({required this.state});

  @override
  Widget build(BuildContext context) {
    final template = state.template;
    final saved = ForkTheme.wornSaved;
    final String? already = state.absorbLook
        ? 'Pick a colour or style above first.'
        : template != null
        ? 'This is the ${template.name} theme.'
        : saved != null
        ? 'Saved as ${saved.name}.'
        : null;
    return _Section(
      'Save',
      note: already ?? 'Keeps this look as a tile on the Theme page, on this device.',
      child: Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.bookmark_add_outlined, size: 18),
          label: const Text('Save theme'),
          onPressed: already != null
              ? null
              : () async {
                  final name = await _askName(
                    context,
                    title: 'Save theme',
                    initial: 'My theme ${ForkTheme.saved.value.length + 1}',
                    action: 'Save',
                  );
                  if (name != null) ForkTheme.saveCurrent(name);
                },
        ),
      ),
    );
  }
}

/// A small window in a theme: its background, a card and the accent.
class _MiniScreen extends StatelessWidget {
  final BoPalette palette;
  final BoThemePrefs prefs;
  final String? pattern;
  const _MiniScreen({required this.palette, required this.prefs, this.pattern});

  @override
  Widget build(BuildContext context) {
    // The card sits low so the background pattern and glow show above it.
    return DecoratedBox(
      decoration: ForkBackdropDecoration(palette: palette, prefs: prefs, pattern: pattern),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 6,
              width: 34,
              decoration: BoxDecoration(color: palette.foreground, borderRadius: BorderRadius.circular(1)),
            ),
            const Spacer(),
            SizedBox(
              height: 40,
              child: Container(
                decoration: BoxDecoration(
                  color: palette.card,
                  border: Border(
                    top: BorderSide(color: palette.edge),
                    left: BorderSide(color: palette.edge),
                    right: BorderSide(color: palette.edge),
                  ),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                ),
                padding: const EdgeInsets.all(7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(color: palette.raised, borderRadius: BorderRadius.circular(2)),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(height: 4, width: 44, color: palette.mutedForeground.withValues(alpha: 0.6)),
                          const SizedBox(height: 7),
                          Container(
                            height: 9,
                            width: 30,
                            decoration: BoxDecoration(color: palette.primary, borderRadius: BorderRadius.circular(2)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Accents extends StatelessWidget {
  final ForkThemeState state;
  const _Accents({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dark = _brightness(context) == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('From the playing book'),
          subtitle: Text(
            'Takes the accent from the cover. BookOrbit keeps the accent picked below.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          value: state.fromCover,
          onChanged: ForkTheme.setFromCover,
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, box) {
            // Each cell, gap included, takes taps: about 47 dp on a phone.
            const cols = 7, gap = 8.0;
            final cell = box.maxWidth / cols;
            return _Fold(
              total: boAccentPickerOrder.length,
              folded: cols * 5, // the 31 vivid colours, then the first pastels
              selected: state.fromCover ? 0 : boAccentPickerOrder.indexWhere((a) => a.id == state.prefs.accent),
              builder: (shown) => Wrap(
                children: [
                  for (final a in boAccentPickerOrder.take(shown))
                    SizedBox.square(
                      dimension: cell,
                      child: Builder(
                        builder: (context) {
                          final picked = !state.fromCover && state.prefs.accent == a.id;
                          return _Pick(
                            selected: picked,
                            hitPadding: gap / 2,
                            semantics: '${a.label} accent',
                            onTap: () => ForkTheme.setAccent(a.id),
                            child: ColoredBox(
                              color: (dark ? a.dark : a.light).toColor(),
                              child: picked
                                  ? Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color: (dark ? a.darkInkWhite : a.lightInkWhite) ? Colors.white : Colors.black,
                                    )
                                  : null,
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _Surfaces extends StatelessWidget {
  final BoThemePrefs prefs;
  const _Surfaces({required this.prefs});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final b = _brightness(context);
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.35,
      children: [
        for (final s in boSurfaces)
          Builder(
            builder: (context) {
              final pal = BoPalette.resolve(prefs.copyWith(surfacePalette: s.id), b);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Pick(
                      selected: prefs.surfacePalette == s.id,
                      semantics: '${s.label} surface',
                      onTap: () => ForkTheme.update((p) => p.copyWith(surfacePalette: s.id)),
                      child: Container(
                        color: pal.ground,
                        padding: const EdgeInsets.only(left: 18, top: 14),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: pal.card,
                            border: Border(
                              top: BorderSide(color: pal.edge),
                              left: BorderSide(color: pal.edge),
                            ),
                            borderRadius: const BorderRadius.only(topLeft: Radius.circular(3)),
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}

/// The background tiles, three rows and the rest behind Show all.
class _Backgrounds extends StatelessWidget {
  final ForkThemeState state;
  const _Backgrounds({required this.state});

  static const _columns = 4;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final pal = ForkTheme.paletteFor(_brightness(context));
    final ids = absorbBackgroundPickerIds;
    return _Fold(
      total: ids.length,
      folded: _columns * 3,
      selected: ids.indexOf(state.pickedBackground),
      builder: (shown) => GridView.count(
        crossAxisCount: _columns,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.9,
        children: [
          for (final id in ids.take(shown))
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Pick(
                    selected: state.pickedBackground == id,
                    semantics: '${boLabel(id)} background',
                    onTap: () => ForkTheme.setBackground(id),
                    child: DecoratedBox(
                      decoration: ForkBackdropDecoration(
                        palette: pal,
                        prefs: state.prefs,
                        pattern: id,
                        glow: false,
                        strength: 3,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  boLabel(id),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Shows the first [folded] of [total] items, with a button for the rest. It
/// opens unfolded when the [selected] item would be hidden.
class _Fold extends StatefulWidget {
  final int total;
  final int folded;
  final int selected;
  final Widget Function(int shown) builder;
  const _Fold({required this.total, required this.folded, required this.selected, required this.builder});

  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> {
  late bool _all = widget.selected >= widget.folded;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: widget.builder(_all ? widget.total : widget.folded),
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _all = !_all),
            icon: Icon(_all ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
            label: Text(_all ? 'Show fewer' : 'Show all ${widget.total}'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            ),
          ),
        ),
      ],
    );
  }
}
