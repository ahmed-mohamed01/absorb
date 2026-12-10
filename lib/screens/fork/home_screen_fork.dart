part of '../home_screen.dart';

const bool _kForkHomeLayout = true;

extension _ForkHomeShelf on HomeScreenState {
  List<Widget> _forkHeroShelf({
    required LibraryProvider lib,
    required String title,
    required IconData icon,
    required List<dynamic> items,
    required bool reading,
    required bool selectionAvailable,
  }) {
    if (items.isEmpty) return const <Widget>[];
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final desktop = isDesktopWorkspace(context);
    final desktopCardWidth = 180 * (_bookshelfCoverSize / 120);
    final heading = forkShelfHeading(context, dashboard: lib.homeDashboard); // Fork: bigger on the Dashboard
    // Fork: on the Dashboard the cards' covers are the Library grid's.
    final covers = lib.homeDashboard && !desktop ? ForkDashboardCovers.of(context, items, _rectangleCovers ? forkPortraitFrame : 1.0) : null;
    Widget card(Map<String, dynamic> item) => RepaintBoundary(
      child: ForkOfflineUnplayable(itemId: item['recentEpisode'] == null ? item['id'] as String? : null, child: _ContinueListeningCard(
        item: item,
        lib: lib,
        player: _player,
        rectangleCovers: _rectangleCovers,
        covers: covers,
        desktopWidth: desktop ? desktopCardWidth : 180,
        reading: reading,
        tapOpensDetails: _cardsOpenDetails,
        selectionMode: selectionAvailable && _selectionMode,
        selected: _selectedItemIds.contains(item['id'] as String?),
        onSelectionToggle:
            selectionAvailable &&
                item['recentEpisode'] == null &&
                item['id'] is String
            ? () => _toggleSelection(item)
            : null,
      )),
    );
    return <Widget>[
      SliverToBoxAdapter(
        child: GestureDetector(
          onTap: _selectionMode
              ? null
              : () => SectionDetailSheet.show(
                  context,
                  title: title,
                  icon: icon,
                  entities: items,
                  coverAspectRatio: _rectangleCovers ? 2 / 3 : 1.0,
                  showSubtitles: _showSubtitles, // Fork
                ),
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Row(
              children: [
                Icon(icon, size: heading?.iconSize ?? 16, color: heading?.iconColor ?? cs.onSurfaceVariant),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: heading?.style ?? tt.titleSmall?.copyWith(
                      fontWeight: FontWeight.w500,
                      color: cs.onSurface.withValues(alpha: 0.8),
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                ),
                if (heading == null) ...[ // Fork: the Dashboard heading has no hairline, so the title keeps its width
                  const SizedBox(width: 12),
                  Expanded(
                    child: Container(
                      height: 0.5,
                      color: cs.outlineVariant.withValues(alpha: 0.2),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      if (!reading && !_cardsOpenDetails && !desktop && !AppPlatform.lacksPhonePlugins)
        const SliverToBoxAdapter(
          child: FeatureHint(
            prefKey: 'hint_continue_listening_gestures',
            message: 'Tap a card to resume. Press and hold to see details.',
          ),
        ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SizedBox(
            // Taller row when 2:3 covers are on; the card's
            // cover alone is ~225 with rectangle covers.
            height: covers?.heroRowHeight(MediaQuery.textScalerOf(context)) ??
                (_rectangleCovers ? 320 : 250) *
                (desktop ? _desktopShelfScale : 1.0),
            child: desktop
                ? SnapScrollList(
                    cardWidth: desktopCardWidth,
                    desktop: true,
                    itemCount: items.length,
                    itemBuilder: (context, i) =>
                        card(items[i] as Map<String, dynamic>),
                  )
                : NotificationListener<ScrollNotification>(
                    // A tick per card the shelf moves past.
                    onNotification: (n) => forkScrollTick(n, spacing: (covers?.heroCardWidth ?? 150) + 10),
                    child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    physics: const BouncingScrollPhysics(),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, i) =>
                        card(items[i] as Map<String, dynamic>),
                  ),
                  ),
          ),
        ),
      ),
    ];
  }

}

/// Soft padding from a small decode, with the full cover above it.
Widget _forkSoftPaddedCover(Widget backdrop, Widget cover) => Stack(fit: StackFit.expand, children: [
  backdrop,
  Container(color: Colors.black.withValues(alpha: 0.15)),
  cover,
]);
