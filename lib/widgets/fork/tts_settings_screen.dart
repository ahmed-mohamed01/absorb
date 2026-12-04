// Fork-owned: Settings > Text to speech, beside Transcription. The defaults
// every book reads with when it has no narration: which voices (the phone's
// or BookOrbit's), the voice, the speed, and whether the mark follows words
// or sentences. A book's own voice and speed are set from the reader's voice
// sheet. See FORK_NOTES.md.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../utils/app_platform.dart';
import '../../services/fork/tts_engines.dart';
import '../../services/fork/tts_settings.dart';
import '../overlay_toast.dart';
import '../settings_tiles.dart';
import 'reader_choices.dart';
import 'theme/surfaces.dart';
import 'tts_voice_sheet.dart';

class ForkTtsSettingsTile extends StatelessWidget {
  const ForkTtsSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    // The web reader has no text to speech to set up.
    if (AppPlatform.isWeb) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return SettingsTile(
      icon: Icons.chrome_reader_mode_outlined,
      title: 'Text to speech',
      subtitle: 'Read ebooks aloud when they have no narration',
      trailing: Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant.withValues(alpha: 0.5)),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const ForkTtsSettingsScreen()),
      ),
    );
  }
}

class ForkTtsSettingsScreen extends StatefulWidget {
  const ForkTtsSettingsScreen({super.key});

  @override
  State<ForkTtsSettingsScreen> createState() => _ForkTtsSettingsScreenState();
}

class _ForkTtsSettingsScreenState extends State<ForkTtsSettingsScreen> {
  bool _loaded = false;
  bool _enabled = true;
  bool _words = true;
  double _speed = 1.0;
  double? _dragSpeed;
  ForkTtsEngineKind _engine = ForkTtsEngineKind.device;
  ForkTtsVoice? _voice;
  bool _picking = false;
  late final bool _bookOrbit = context.read<AuthProvider>().isBookOrbit;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await ForkTtsSettings.enabled();
    final words = await ForkTtsSettings.followWords();
    final speed = await ForkTtsSettings.defaultSpeed();
    final engine = await ForkTtsSettings.engine(bookOrbit: _bookOrbit);
    final voice = await ForkTtsSettings.defaultVoice(engine);
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _words = words;
      _speed = speed;
      _engine = engine;
      _voice = voice;
      _loaded = true;
    });
  }

  Future<void> _pickVoice() async {
    if (_picking) return;
    setState(() => _picking = true);
    final api = context.read<AuthProvider>().apiService;
    final wanted = _engine;
    ForkTtsEngine? engine;
    try {
      final (e, choice) = await forkTtsPrepare(
        ForkTtsChoice(engine: wanted, voice: _voice, speed: _speed),
        api,
      );
      engine = e;
      if (!mounted) return;
      if (choice.engine != wanted) {
        // BookOrbit had no voices to give; a phone voice picked here would
        // land in BookOrbit's place.
        showOverlayToast(context, "BookOrbit's voices could not be reached",
            icon: Icons.error_outline_rounded);
        return;
      }
      await showForkTtsVoiceSheet(
        context,
        engine: e,
        choice: choice,
        showSpeed: false,
        onChanged: (c, _) async {
          if (c.voice != null) await ForkTtsSettings.setDefaultVoice(c.engine, c.voice!);
          if (mounted) setState(() => _voice = c.voice);
        },
      );
    } finally {
      await engine?.dispose();
      if (mounted) setState(() => _picking = false);
    }
  }

  Widget _section(String title) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Text(
        title,
        style: tt.titleSmall?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final speed = _dragSpeed ?? _speed;
    final hint = tt.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: forkPageToolbarHeight(context),
        title: forkPageTitle(context, const Text('Text to speech'), title: 'Text to speech'),
      ),
      body: !_loaded
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                SwitchListTile(
                  title: const Text('Read ebooks aloud'),
                  subtitle: Text(
                    'Read along on an ebook with no narration or audiobook reads it with a voice',
                    style: hint,
                  ),
                  value: _enabled,
                  onChanged: (v) {
                    setState(() => _enabled = v);
                    ForkTtsSettings.setEnabled(v);
                  },
                ),
                if (_bookOrbit) ...[
                  _section('Voices'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: forkReaderChoices<ForkTtsEngineKind>(
                      colors: cs,
                      choices: const [
                        (ForkTtsEngineKind.server, 'BookOrbit', null),
                        (ForkTtsEngineKind.device, 'This phone', null),
                      ],
                      selected: _engine,
                      onSelected: (e) async {
                        await ForkTtsSettings.setEngine(e);
                        final v = await ForkTtsSettings.defaultVoice(e);
                        if (mounted) {
                          setState(() {
                            _engine = e;
                            _voice = v;
                          });
                        }
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      _engine == ForkTtsEngineKind.server
                          ? "BookOrbit's voices sound more natural and need the server."
                          : "The phone's voices work offline and on every account.",
                      style: hint,
                    ),
                  ),
                ],
                _section('Defaults'),
                ListTile(
                  title: const Text('Voice'),
                  subtitle: Text(
                    _voice == null
                        ? (_engine == ForkTtsEngineKind.server ? 'Your BookOrbit voice' : 'The phone\'s default')
                        : [_voice!.label, _voice!.locale].where((s) => s.isNotEmpty).join(' · '),
                    style: hint,
                  ),
                  trailing: SizedBox(
                    width: 24,
                    height: 24,
                    child: _picking
                        ? const Padding(
                            padding: EdgeInsets.all(3),
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant.withValues(alpha: 0.5)),
                  ),
                  onTap: _pickVoice,
                ),
                ListTile(
                  title: Text('Speed ${speed.toStringAsFixed(1)}x'),
                  subtitle: Slider(
                    value: speed,
                    min: ForkTtsSettings.minSpeed,
                    max: ForkTtsSettings.maxSpeed,
                    divisions: 25,
                    label: '${speed.toStringAsFixed(1)}x',
                    onChanged: (v) => setState(() => _dragSpeed = v),
                    onChangeEnd: (v) {
                      final s = ForkTtsSettings.clampSpeed(v);
                      setState(() {
                        _dragSpeed = null;
                        _speed = s;
                      });
                      ForkTtsSettings.setDefaultSpeed(s);
                    },
                  ),
                ),
                _section('Follow'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: forkReaderChoices<bool>(
                    colors: cs,
                    choices: const [(true, 'Word', null), (false, 'Sentence', null)],
                    selected: _words,
                    onSelected: (v) {
                      setState(() => _words = v);
                      ForkTtsSettings.setFollowWords(v);
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Text(
                    'The sentence being read is always lit. Word also marks each word as it is heard.',
                    style: hint,
                  ),
                ),
              ],
            ),
    );
  }
}
