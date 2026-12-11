// Fork-owned: the Themes sheet from Home's corner menu, BookOrbit's theme
// pickers plus ready-made themes, and the Custom theme sheet over it. Changes
// apply at once and go to the account's BookOrbit theme (theme_store.dart).
// New text is plain constants (FORK_NOTES rule 4). See FORK_NOTES.md.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../main.dart' show flatNotifier;
import '../../../services/fork/haptics.dart';
import '../../../services/fork/theme/bo_palette.dart';
import '../../../services/fork/corner_style.dart';
import '../../../services/fork/theme/bo_theme.dart';
import '../../../services/fork/theme/fork_styles.dart';
import '../../../services/fork/theme/theme_store.dart';
import '../shelf_sheet_frame.dart';
import 'backdrop.dart';

/// The Themes sheet from Home's corner menu (home_menu.dart), in the same
/// frame and header as a Home shelf's sheet.
class ForkThemeScreen extends StatelessWidget {
  /// The sheet's scroll controller, so dragging the list drags the sheet.
  final ScrollController? scrollController;

  const ForkThemeScreen({super.key, this.scrollController});

  /// Opens the Themes sheet.
  static void show(BuildContext context) =>
      forkShowShelfSheet<void>(context, (context, scrollController) => ForkThemeScreen(scrollController: scrollController));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([ForkTheme.notifier, ForkTheme.saved]),
      builder: (context, _) {
        final s = ForkTheme.notifier.value;
        final current = s.template;
        final worn = current == null ? ForkTheme.wornSaved : null;
        final list = ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            const _SyncCard(),
            _Section(
              'Styles',
              trailing: s.absorbLook ? 'Absorb' : s.style?.name ?? current?.name ?? worn?.name ?? 'Custom',
              // Two lines kept for every note, so picking a theme never moves the grid.
              noteLines: 2,
              note: s.absorbLook
                  ? 'Absorb\'s own look. Its colour is set in Appearance.'
                  : s.style?.description ??
                        current?.description ??
                        (worn != null ? 'Saved on this device.' : 'Your own accent, surface, background and type.'),
              child: _StyleGrid(state: s, custom: !s.absorbLook && s.style == null && current == null && worn == null),
            ),
            _Section(
              'Colour themes',
              note: 'Colour and background only. Headings go back to the style\'s own font.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
        );
        return Column(
          children: [
            const ForkSheetHeader(icon: Icons.palette_outlined, title: 'Themes'),
            Expanded(child: list),
          ],
        );
      },
    );
  }
}

/// Custom: every BookOrbit theme picker, opened from the ninth tile as a
/// second sheet over the Themes sheet.
class ForkCustomThemeScreen extends StatelessWidget {
  /// The sheet's scroll controller, so dragging the list drags the sheet.
  final ScrollController? scrollController;

  const ForkCustomThemeScreen({super.key, this.scrollController});

  /// Opens the Custom sheet.
  static void show(BuildContext context) => forkShowShelfSheet<void>(
    context,
    (context, scrollController) => ForkCustomThemeScreen(scrollController: scrollController),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([ForkTheme.notifier, ForkTheme.saved]),
      builder: (context, _) => _customPage(ForkTheme.notifier.value),
    );
  }

  Widget _customPage(ForkThemeState s) => Column(
    children: [
      const ForkSheetHeader(icon: Icons.tune_rounded, title: 'Custom theme'),
      Expanded(child: _customList(s)),
    ],
  );

  Widget _customList(ForkThemeState s) => ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        if (s.absorbLook)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _Notice('The Absorb theme is in use. Corners apply to it; anything else below switches to a BookOrbit theme.'),
          ),
        _Section(
          'Style',
          note: s.prefs.isNostalgia
              ? 'Plain grounds and a soft glow.'
              : 'Accent-tinted surfaces, BookOrbit\'s fonts and a background pattern.',
          child: _Segments<String>(
            value: s.prefs.style,
            options: const {boStyleBookOrbit: 'BookOrbit', boStyleNostalgia: 'Nostalgia'},
            onChanged: (v) => ForkTheme.update((p) => p.copyWith(style: v)),
          ),
        ),
        _Section(
          'Type',
          trailing: s.wornType?.label ?? 'Phone font',
          note: 'The heading font. Text stays in Inter. Kept on this device: BookOrbit has no font setting.',
          child: _Types(state: s),
        ),
        _Section(
          'Accent',
          trailing: s.fromCover ? 'From cover' : s.tint != null ? 'Style\'s own' : s.prefs.accentPreset.label,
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
            note: absorbOnlyBackgrounds.containsKey(s.pickedBackground)
                ? '${boLabel(s.pickedBackground)} only shows in Lectern. BookOrbit shows Vinyl.'
                : null,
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
          note: 'For every theme, Absorb included. Absorb is the app\'s original rounder corners and stays on this device.',
          child: ValueListenableBuilder<ForkCornerStyle>(
            valueListenable: ForkCorners.style,
            builder: (context, style, _) => _Segments<String>(
              value: forkCornersShown(style, s.prefs.radius),
              options: const {'sharp': 'Sharp', 'default': 'Default', 'rounded': 'Rounded', forkAbsorbCornersId: 'Absorb'},
              onChanged: ForkTheme.setCorners,
            ),
          ),
        ),
        _SaveTheme(state: s),
      ],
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
                  onChanged: (v) {
                    ForkHaptics.toggle(v);
                    ForkTheme.setFollowBookOrbit(v);
                  },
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

  /// Lines kept for [note] whatever its length, so a changing note never
  /// moves what is below it.
  final int? noteLines;
  const _Section(this.title, {required this.child, this.trailing, this.note, this.noteLines});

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
            if (noteLines case final lines?)
              SizedBox(
                height: MediaQuery.textScalerOf(
                  context,
                ).scale(lines * (tt.bodySmall?.fontSize ?? 12) * (tt.bodySmall?.height ?? 1.33)),
                child: Text(
                  note!,
                  maxLines: lines,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              )
            else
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
        onSelectionChanged: (v) {
          ForkHaptics.segmentTick();
          onChanged(v.first);
        },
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
  final String? hint;
  final VoidCallback? onLongPress;

  /// Room around the tile that still takes taps (small swatches).
  final double hitPadding;
  const _Pick({
    required this.selected,
    required this.onTap,
    required this.child,
    required this.semantics,
    this.hint,
    this.onLongPress,
    this.hitPadding = 0,
  });

  void _tap() {
    if (!selected) ForkHaptics.segmentTick();
    onTap();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final r = _controlRadius();
    return Semantics(
      button: true,
      selected: selected,
      label: semantics,
      hint: hint,
      onTap: _tap,
      onLongPress: onLongPress,
      onLongPressHint: onLongPress == null ? null : 'rename or delete',
      // Passes the cell's own constraints on, as a plain tile would get them.
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          // The ring is drawn over the tile's edge, so tiles line up with the
          // page's other content; the label says it all, so the tile's own text
          // isn't read twice.
          Padding(
            padding: EdgeInsets.all(hitPadding),
            child: ExcludeSemantics(
              child: Container(
                foregroundDecoration: selected
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(r),
                        border: Border.all(color: cs.primary, width: 2),
                      )
                    : null,
                child: ClipRRect(borderRadius: BorderRadius.circular(r), child: child),
              ),
            ),
          ),
          // Over the preview, so the press shows on it; the whole cell takes taps.
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(r),
                excludeFromSemantics: true,
                onTap: _tap,
                onLongPress: onLongPress,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lays [tiles] out [cols] to a row. Tiles in a grid share one height.
Widget _rows(List<Widget> tiles, {required int cols, double gap = 10}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    for (var i = 0; i < tiles.length; i += cols)
      Padding(
        padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var j = i; j < i + cols; j++) ...[
              if (j > i) SizedBox(width: gap),
              Expanded(child: j < tiles.length ? tiles[j] : const SizedBox.shrink()),
            ],
          ],
        ),
      ),
  ],
);

/// The colours a tile is drawn in: its theme's, not the page's.
class _Look {
  final Color card, edge, fg, muted, accent, onAccent;
  const _Look({
    required this.card,
    required this.edge,
    required this.fg,
    required this.muted,
    required this.accent,
    required this.onAccent,
  });

  _Look.of(BoPalette p)
    : card = p.card,
      edge = p.edge,
      fg = p.foreground,
      muted = p.mutedForeground,
      accent = p.primary,
      onAccent = p.onPrimary;

  _Look.scheme(ColorScheme cs)
    : card = cs.surfaceContainerHigh,
      edge = cs.outlineVariant,
      fg = cs.onSurface,
      muted = cs.onSurfaceVariant,
      accent = cs.primary,
      onAccent = cs.onPrimary;
}

/// A tiny now-playing card: cover, title and author, progress and play.
class _MiniPlayer extends StatelessWidget {
  final _Look look;
  const _MiniPlayer(this.look);

  @override
  Widget build(BuildContext context) {
    Widget line(double height, double width, Color color) => FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: width,
      child: Container(
        height: height,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1)),
      ),
    );
    return Container(
      height: 38,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: look.card,
        border: Border.all(color: look.edge),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Container(
            width: 18,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [look.accent, Color.lerp(look.accent, look.card, 0.7)!],
              ),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                line(4, 0.8, look.fg.withValues(alpha: 0.85)),
                const SizedBox(height: 3),
                line(3, 0.5, look.muted.withValues(alpha: 0.7)),
                const SizedBox(height: 4),
                Stack(children: [line(3, 1, look.edge), line(3, 0.62, look.accent)]),
              ],
            ),
          ),
          const SizedBox(width: 7),
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(color: look.accent, borderRadius: BorderRadius.circular(5)),
            child: Icon(Icons.play_arrow_rounded, size: 16, color: look.onAccent),
          ),
        ],
      ),
    );
  }
}

/// A Style's tile: its backdrop with a heading in its type and a now-playing
/// card, over its name, all in its own colours.
class _StyleTile extends StatelessWidget {
  final String name;
  final String detail;
  final String description;
  final String sample;

  /// The heading face, or null for the platform's own (the Absorb tile).
  final ForkType? type;
  final _Look look;
  final Decoration backdrop;
  final bool selected;
  final VoidCallback onTap;

  const _StyleTile({
    required this.name,
    required this.detail,
    required this.description,
    required this.sample,
    required this.type,
    required this.look,
    required this.backdrop,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final dark = look.card.computeLuminance() < 0.2;
    final platformFont = Typography.material2021(platform: Theme.of(context).platform).black.titleMedium?.fontFamily;
    return _Pick(
      selected: selected,
      semantics: '$name style, $description',
      onTap: onTap,
      child: ColoredBox(
        color: look.card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 108,
              child: DecoratedBox(
                decoration: backdrop,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 2, top: 2),
                        // A picture of the style, so it keeps its size.
                        child: Text(
                          sample,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            fontFamily: type?.heading ?? platformFont,
                            fontWeight: type?.weight ?? FontWeight.w600,
                            fontStyle: type?.style,
                            fontSize: 15,
                            height: 1.25,
                            // Accent headings only on dark grounds: the light
                            // accents are too pale to read as text.
                            color: type != null && dark ? look.accent : look.fg,
                          ),
                        ),
                      ),
                      const Spacer(),
                      _MiniPlayer(look),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 8, 9),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.labelLarge?.copyWith(color: look.fg, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.labelSmall?.copyWith(color: look.muted),
                        ),
                      ],
                    ),
                  ),
                  if (selected)
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(color: look.accent, borderRadius: BorderRadius.circular(5)),
                      child: Icon(Icons.check_rounded, size: 15, color: look.onAccent),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The Absorb theme first, then the Styles, two to a row, and Custom last.
class _StyleGrid extends StatelessWidget {
  final ForkThemeState state;

  /// Whether Custom is worn, which marks its tile.
  final bool custom;
  const _StyleGrid({required this.state, required this.custom});

  @override
  Widget build(BuildContext context) {
    final b = _brightness(context);
    final flat = flatNotifier.value;
    final worn = state.style;
    final upstream = ForkTheme.upstreamScheme(b) ?? Theme.of(context).colorScheme;
    return _rows(cols: 2, [
      // Upstream's own look: its app colour fading down into the ground.
      _StyleTile(
        name: 'Absorb',
        detail: 'Default',
        description: 'Absorb\'s own look',
        sample: 'Good evening',
        type: null,
        look: _Look.scheme(upstream),
        backdrop: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.alphaBlend(
                upstream.primary.withValues(alpha: b == Brightness.dark ? 0.32 : 0.22),
                upstream.surface,
              ),
              upstream.surface,
            ],
          ),
        ),
        selected: state.absorbLook,
        onTap: ForkTheme.useAbsorbLook,
      ),
      for (final st in forkStyles)
        Builder(
          builder: (context) {
            final prefs = st.template.applyTo(state.prefs);
            final pal = BoPalette.resolve(prefs, b, flat: flat, coverAccent: st.tint);
            final type = forkTypeById[st.type] ?? forkTypes.first;
            final pattern = st.absorbBackground ?? st.template.background;
            return _StyleTile(
              name: st.name,
              detail: type.label,
              description: st.description,
              sample: st.sample,
              type: type,
              look: _Look.of(pal),
              // Drawn stronger, so faint patterns still read at tile size.
              backdrop: ForkBackdropDecoration(palette: pal, prefs: prefs, pattern: pattern, strength: 2),
              selected: identical(worn, st),
              onTap: () => ForkTheme.applyStyle(st),
            );
          },
        ),
      _CustomTile(selected: custom),
    ]);
  }
}

/// The colour themes and the saved ones, four to a row: a swatch of each
/// theme's ground and accent over its name.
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
    final tt = Theme.of(context).textTheme;
    Widget tile(
      String name,
      BoThemePrefs prefs, {
      String? pattern,
      Color? tint,
      required bool selected,
      required VoidCallback onTap,
      VoidCallback? onLongPress,
    }) {
      final pal = BoPalette.resolve(prefs, b, coverAccent: tint, flat: flat);
      return _Pick(
        selected: selected,
        semantics: '$name theme',
        onTap: onTap,
        onLongPress: onLongPress,
        child: ColoredBox(
          color: pal.card,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 40,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: DecoratedBox(
                      decoration: ForkBackdropDecoration(palette: pal, prefs: prefs, pattern: pattern),
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: Container(
                          margin: const EdgeInsets.all(5),
                          width: 22,
                          height: 6,
                          decoration: BoxDecoration(color: pal.primary, borderRadius: BorderRadius.circular(1)),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelSmall?.copyWith(
                    color: pal.foreground,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Three to a row once large text would cut the names short.
    final cols = MediaQuery.textScalerOf(context).scale(1) > 1.15 ? 3 : 4;
    return _rows(cols: cols, gap: 8, [
      for (final t in boThemeTemplates)
        tile(t.name, t.applyTo(state.prefs), selected: current == t, onTap: () => ForkTheme.applyTemplate(t)),
      for (final t in saved)
        Builder(
          builder: (context) {
            final worn = t.stateWith(state.prefs);
            return tile(
              t.name,
              worn.prefs,
              pattern: worn.background,
              tint: worn.tint,
              selected: identical(t, this.worn),
              onTap: () => ForkTheme.applySaved(t),
              onLongPress: () => _savedActions(context, t),
            );
          },
        ),
    ]);
  }
}

/// Opens Custom, as the Styles grid's last cell: a dashed outline round a
/// paint wheel, so it reads as "make your own" and not as one more style.
class _CustomTile extends StatelessWidget {
  final bool selected;
  const _CustomTile({required this.selected});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final r = _controlRadius();
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 108,
          child: Center(
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(r),
                gradient: const SweepGradient(
                  colors: [
                    Color(0xFFE8C27A),
                    Color(0xFFFF8A65),
                    Color(0xFFF06292),
                    Color(0xFF7986CB),
                    Color(0xFF4DD0E1),
                    Color(0xFF9CCC65),
                    Color(0xFFE8C27A),
                  ],
                ),
              ),
              child: const Icon(Icons.brush_rounded, size: 24, color: Color(0xDD000000)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 9),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Custom',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Make your own',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (selected)
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(5)),
                  child: Icon(Icons.check_rounded, size: 15, color: cs.onPrimary),
                )
              else
                Icon(Icons.chevron_right_rounded, size: 20, color: cs.primary),
            ],
          ),
        ),
      ],
    );
    return _Pick(
      selected: selected,
      semantics: 'Custom theme',
      hint: 'opens the custom theme editor',
      onTap: () => ForkCustomThemeScreen.show(context),
      // Worn, the ring takes the dashed outline's place.
      child: selected
          ? body
          : CustomPaint(
              painter: _DashedOutline(color: cs.outline, radius: r),
              child: body,
            ),
    );
  }
}

class _DashedOutline extends CustomPainter {
  final Color color;
  final double radius;
  const _DashedOutline({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final outline = Path()
      ..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.75), Radius.circular(radius)));
    for (final m in outline.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 10) {
        canvas.drawPath(m.extractPath(d, math.min(d + 6, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedOutline old) => old.color != color || old.radius != radius;
}

/// The Custom sheet's heading fonts: the style's own, then each pairing.
class _Types extends StatelessWidget {
  final ForkThemeState state;
  const _Types({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    // Nostalgia's own is the phone's font, not the app's Inter.
    final phoneFont = Typography.material2021(platform: Theme.of(context).platform).black.titleMedium?.fontFamily;
    Widget tile(String? id, String label, ForkType? face) => _Pick(
      selected: state.type == id,
      semantics: '$label type',
      onTap: () => ForkTheme.setType(id),
      child: Container(
        color: cs.surfaceContainerHigh,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        child: Column(
          children: [
            Text(
              'Aa',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: face?.heading ?? phoneFont,
                fontWeight: face?.weight ?? FontWeight.w600,
                fontStyle: face?.style,
                fontSize: 22,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
    return _rows(cols: 4, gap: 8, [
      tile(null, 'Style\'s own', forkOwnType(state.prefs)),
      for (final t in forkTypes) tile(t.id, t.label, t),
    ]);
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

/// The Custom sheet's last section: keep this look as a tile.
class _SaveTheme extends StatelessWidget {
  final ForkThemeState state;
  const _SaveTheme({required this.state});

  @override
  Widget build(BuildContext context) {
    final template = state.template;
    final style = state.style;
    final saved = ForkTheme.wornSaved;
    final String? already = state.absorbLook
        ? 'Pick a colour or style above first.'
        : style != null
        ? 'This is the ${style.name} style.'
        : template != null
        ? 'This is the ${template.name} theme.'
        : saved != null
        ? 'Saved as ${saved.name}.'
        : null;
    return _Section(
      'Save',
      note: already ?? 'Keeps this look as a tile in Themes, on this device.',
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
          onChanged: (v) {
            ForkHaptics.toggle(v);
            ForkTheme.setFromCover(v);
          },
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
              selected: state.fromCover || state.tint != null ? 0 : boAccentPickerOrder.indexWhere((a) => a.id == state.prefs.accent),
              builder: (shown) => Wrap(
                children: [
                  for (final a in boAccentPickerOrder.take(shown))
                    SizedBox.square(
                      dimension: cell,
                      child: Builder(
                        builder: (context) {
                          final picked = !state.fromCover && state.tint == null && state.prefs.accent == a.id;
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
