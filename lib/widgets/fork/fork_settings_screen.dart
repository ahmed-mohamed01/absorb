// Fork-owned: the Fork settings page and its entry in Settings > Advanced.
// Every setting only this fork has goes here, so Settings itself keeps one
// hook line. See FORK_NOTES.md.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'theme/surfaces.dart'; // Fork

import '../../providers/library_provider.dart';
import '../../services/fork/library_snapshot.dart';
import '../../services/fork/offline_library_cache.dart';
import '../../services/fork/offline_library_cache_model.dart';

import '../../services/fork/fork_settings.dart';
import '../../services/fork/haptics.dart';
import '../../services/fork/unattended_policy.dart';

/// The Fork settings row in Settings.
class ForkSettingsTile extends StatelessWidget {
  const ForkSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListTile(
      leading: Icon(Icons.call_split_rounded, color: cs.primary),
      title: const Text('Fork settings'),
      subtitle: Text(
        'Settings only this build has',
        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
      ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: cs.onSurfaceVariant.withValues(alpha: 0.5),
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const ForkSettingsScreen()),
      ),
    );
  }
}

class ForkSettingsScreen extends StatefulWidget {
  const ForkSettingsScreen({super.key});

  @override
  State<ForkSettingsScreen> createState() => _ForkSettingsScreenState();
}

class _ForkSettingsScreenState extends State<ForkSettingsScreen> {
  /// Whether the phone can play Light and Strong (null until known, or off
  /// Android).
  bool? _levelsSupported;

  @override
  void initState() {
    super.initState();
    ForkHaptics.levelsSupported().then((v) {
      if (mounted) setState(() => _levelsSupported = v);
    });
  }

  /// On: the download starts shortly. Off: it stops and everything it
  /// saved for this account goes, covers it fetched included.
  Future<void> _setCacheLibraryOffline(BuildContext context, bool on) async {
    ForkHaptics.toggle(on);
    final lib = context.read<LibraryProvider>();
    final scope = ForkLibrarySnapshot.currentScope;
    await ForkSettings.setCacheLibraryOffline(on);
    if (on) {
      lib.forkStartOfflineCache();
    } else {
      unawaited(ForkOfflineLibraryCache.instance.turnOff(scope));
    }
    if (mounted) setState(() {});
  }

  static String _clock(BuildContext context, int minutes) =>
      TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context);

  Future<void> _pickNightTime({required bool start}) async {
    final current = start
        ? ForkSettings.unattendedNightStart
        : ForkSettings.unattendedNightEnd;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked == null) return;
    final m = picked.hour * 60 + picked.minute;
    await ForkSettings.setUnattendedNightHours(
      start ? m : ForkSettings.unattendedNightStart,
      start ? ForkSettings.unattendedNightEnd : m,
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: forkPageToolbarHeight(context),
        title: forkPageTitle(context, const Text('Fork settings'), title: 'Fork settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(
              'Covers',
              style: tt.titleSmall?.copyWith(
                color: cs.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SwitchListTile(
            title: const Text("Each book's own cover shape"),
            subtitle: Text(
              ForkSettings.ownCoverShapes
                  ? 'Ebooks are portrait and audiobooks square in the Library grid, Dashboard and author and narrator pages'
                  : 'Every cover follows the library\'s cover shape',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            value: ForkSettings.ownCoverShapes,
            onChanged: (v) async {
              ForkHaptics.toggle(v);
              await ForkSettings.setOwnCoverShapes(v);
              if (mounted) setState(() {});
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'Series',
              style: tt.titleSmall?.copyWith(
                color: cs.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SwitchListTile(
            title: const Text('Show single-book series as books'),
            subtitle: Text(
              ForkSettings.singleBookSeriesAsBooks
                  ? 'With Collapse series on, a series of one book shows as that book in the Library and author pages'
                  : 'With Collapse series on, a series of one book shows as a series',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            value: ForkSettings.singleBookSeriesAsBooks,
            onChanged: (v) async {
              ForkHaptics.toggle(v);
              await ForkSettings.setSingleBookSeriesAsBooks(v);
              if (mounted) setState(() {});
            },
          ),
          if (context.read<LibraryProvider>().forkSnapshotOn) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                'Offline',
                style: tt.titleSmall?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ValueListenableBuilder<ForkOfflineCacheStatus>(
              valueListenable: ForkOfflineLibraryCache.instance.status,
              builder: (context, status, _) => SwitchListTile(
                title: const Text('Cache Library for offline viewing'),
                subtitle: Text(
                  forkOfflineCacheSummary(
                    on: ForkSettings.cacheLibraryOffline,
                    phase: status.phase,
                    done: status.done,
                    total: status.total,
                    bytes: status.bytes,
                  ),
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
                value: ForkSettings.cacheLibraryOffline,
                onChanged: status.phase == ForkCachePhase.removing
                    ? null
                    : (v) => _setCacheLibraryOffline(context, v),
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'Listening while away',
              style: tt.titleSmall?.copyWith(
                color: cs.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SwitchListTile(
            title: const Text('Ask if still listening'),
            subtitle: Text(
              'After ${ForkSettings.unattendedMinutes} min without a touch or a player control, a chime and a one-minute fade. '
              'Tap, shake or press the headset to carry on; otherwise it pauses where it is and asks if you are there',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            value: ForkSettings.stillListeningCheck,
            onChanged: (v) async {
              ForkHaptics.toggle(v);
              await ForkSettings.setStillListeningCheck(v);
              if (mounted) setState(() {});
            },
          ),
          SwitchListTile(
            title: const Text("Don't finish books while away"),
            subtitle: Text(
              'Near the end of a book, after 10 min without a touch, the same chime and fade, '
              'and a pause just before the end at the latest, so the book is not marked finished unheard',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            value: ForkSettings.unattendedEndGuard,
            onChanged: (v) async {
              ForkHaptics.toggle(v);
              await ForkSettings.setUnattendedEndGuard(v);
              if (mounted) setState(() {});
            },
          ),
          SwitchListTile(
            title: const Text('Only at night'),
            subtitle: Text(
              !ForkSettings.unattendedNightOnly
                  ? 'Both checks run at any time of day'
                  : ForkSettings.unattendedNightStart ==
                        ForkSettings.unattendedNightEnd
                  ? 'Night starts and ends at the same time, so both checks run all day'
                  : 'Both checks run only between ${_clock(context, ForkSettings.unattendedNightStart)} and ${_clock(context, ForkSettings.unattendedNightEnd)}',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            value: ForkSettings.unattendedNightOnly,
            onChanged: (v) async {
              ForkHaptics.toggle(v);
              await ForkSettings.setUnattendedNightOnly(v);
              if (mounted) setState(() {});
            },
          ),
          if (ForkSettings.unattendedNightOnly) ...[
            ListTile(
              title: const Text('Night starts'),
              trailing: Text(
                _clock(context, ForkSettings.unattendedNightStart),
                style: tt.bodyMedium,
              ),
              onTap: () => _pickNightTime(start: true),
            ),
            ListTile(
              title: const Text('Night ends'),
              trailing: Text(
                _clock(context, ForkSettings.unattendedNightEnd),
                style: tt.bodyMedium,
              ),
              onTap: () => _pickNightTime(start: false),
            ),
          ],
          ListTile(
            title: const Text('Away after'),
            subtitle: Text(
              'How long without a touch counts as away',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            trailing: DropdownButton<int>(
              value:
                  forkUnattendedMinuteChoices.contains(
                    ForkSettings.unattendedMinutes,
                  )
                  ? ForkSettings.unattendedMinutes
                  : forkUnattendedDefaultMinutes,
              underline: const SizedBox.shrink(),
              items: [
                for (final m in forkUnattendedMinuteChoices)
                  DropdownMenuItem(value: m, child: Text('$m min')),
              ],
              onChanged: (m) async {
                if (m == null) return;
                await ForkSettings.setUnattendedMinutes(m);
                if (mounted) setState(() {});
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'Haptics',
              style: tt.titleSmall?.copyWith(
                color: cs.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SwitchListTile(
            title: const Text('Vibration feedback'),
            subtitle: Text(
              ForkHaptics.enabled
                  ? "On taps, switches, choices, long presses and swipes. Android's Touch feedback setting still applies"
                  : 'No vibration anywhere in the app',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            value: ForkHaptics.enabled,
            onChanged: (v) async {
              await ForkHaptics.setEnabled(v);
              ForkHaptics.toggle(v);
              if (mounted) setState(() {});
            },
          ),
          if (ForkHaptics.enabled) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<ForkHapticLevel>(
                  showSelectedIcon: false,
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    shape: WidgetStatePropertyAll(
                      RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  segments: [
                    ButtonSegment(
                      value: ForkHapticLevel.light,
                      label: const Text('Light'),
                      enabled: _levelsSupported != false,
                    ),
                    const ButtonSegment(
                      value: ForkHapticLevel.standard,
                      label: Text('Standard'),
                    ),
                    ButtonSegment(
                      value: ForkHapticLevel.strong,
                      label: const Text('Strong'),
                      enabled: _levelsSupported != false,
                    ),
                  ],
                  selected: {
                    _levelsSupported == false
                        ? ForkHapticLevel.standard
                        : ForkHaptics.level,
                  },
                  // setLevel takes the level at once, so the tap's own
                  // press, played just after, is a sample at it.
                  onSelectionChanged: (v) async {
                    await ForkHaptics.setLevel(v.first);
                    if (mounted) setState(() {});
                  },
                ),
              ),
            ),
            if (_levelsSupported == false)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  "This phone's vibration motor plays only Standard",
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            SwitchListTile(
              title: const Text('Vibrate on taps'),
              subtitle: Text(
                'Buttons, tabs, list rows and the navigation bar',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              value: ForkHaptics.taps,
              onChanged: (v) async {
                await ForkHaptics.setTaps(v);
                if (mounted) setState(() {});
              },
            ),
            SwitchListTile(
              title: const Text('Tick while scrolling Currently reading'),
              subtitle: Text(
                'A faint tick for each card the shelf on Home moves past',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              value: ForkHaptics.homeTicks,
              onChanged: (v) async {
                ForkHaptics.toggle(v);
                await ForkHaptics.setHomeTicks(v);
                if (mounted) setState(() {});
              },
            ),
            SwitchListTile(
              title: const Text('Tap at the end of a list'),
              subtitle: Text(
                'When a flung list runs into its top or bottom',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              value: ForkHaptics.edgeBump,
              onChanged: (v) async {
                ForkHaptics.toggle(v);
                await ForkHaptics.setEdgeBump(v);
                if (mounted) setState(() {});
              },
            ),
          ],
        ],
      ),
    );
  }
}
