// Fork-owned: the voice sheet text to speech opens from the reader's player
// bar, and the voice picker the Text to speech settings use. Speed, the
// voice in use and four others (the recently picked first) with a sample of
// each and the rest a tap away, and whether the choice applies to every
// book or this one. See FORK_NOTES.md.

import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import '../../services/fork/tts_engines.dart';
import '../../services/fork/tts_settings.dart';
import 'reader_choices.dart';

const kForkTtsSample = 'This is how this voice sounds.';

bool _opening = false;

/// Opens the voice sheet once its voices are in, so it opens whole. [onChanged]
/// gets every change as it is made, with whether it is for this book only;
/// without [itemId] there is no book, and the change is always the default.
Future<void> showForkTtsVoiceSheet(
  BuildContext context, {
  required ForkTtsEngine engine,
  required ForkTtsChoice choice,
  required Future<void> Function(ForkTtsChoice choice, bool forBook) onChanged,
  String? itemId,
  bool forBook = false,
  bool showSpeed = true,
  String sample = kForkTtsSample,
  Future<void> Function()? beforePreview,
}) async {
  if (_opening) return;
  _opening = true;
  List<ForkTtsVoice>? voices;
  var recent = const <String>[];
  try {
    (voices, recent) = await (
      engine.voices().timeout(const Duration(seconds: 8)),
      ForkTtsSettings.recentVoices(choice.engine),
    ).wait;
  } catch (e) {
    debugPrint('[TTS] voices not read: $e');
  } finally {
    _opening = false;
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    ),
    builder: (_) => _ForkTtsVoiceSheet(
      voices: voices,
      recent: recent,
      engine: engine,
      choice: choice,
      onChanged: onChanged,
      itemId: itemId,
      forBook: forBook,
      showSpeed: showSpeed,
      sample: sample,
      beforePreview: beforePreview,
    ),
  );
}

class _ForkTtsVoiceSheet extends StatefulWidget {
  const _ForkTtsVoiceSheet({
    required this.voices,
    required this.recent,
    required this.engine,
    required this.choice,
    required this.onChanged,
    required this.itemId,
    required this.forBook,
    required this.showSpeed,
    required this.sample,
    required this.beforePreview,
  });

  /// Null when they could not be read.
  final List<ForkTtsVoice>? voices;
  final List<String> recent;
  final ForkTtsEngine engine;
  final ForkTtsChoice choice;
  final Future<void> Function(ForkTtsChoice choice, bool forBook) onChanged;
  final String? itemId;
  final bool forBook;
  final bool showSpeed;
  final String sample;
  final Future<void> Function()? beforePreview;

  @override
  State<_ForkTtsVoiceSheet> createState() => _ForkTtsVoiceSheetState();
}

class _ForkTtsVoiceSheetState extends State<_ForkTtsVoiceSheet> {
  late ForkTtsChoice _choice = widget.choice;
  late bool _forBook = widget.forBook;
  bool _allLanguages = false;
  double? _dragSpeed;
  late List<ForkTtsVoice> _shown = _pick();
  // Set once as the sheet opens, so a pick doesn't move rows under a finger.
  late final List<ForkTtsVoice> _short = forkTtsShortList(
    [..._shown, ...?widget.voices?.where((v) => !_shown.contains(v))],
    _choice.voice,
    widget.recent,
  );
  bool _expanded = false;

  String get _language {
    final from = _choice.voice?.locale ?? '';
    final l = from.isNotEmpty ? from : PlatformDispatcher.instance.locale.toLanguageTag();
    return l.split(RegExp('[-_]')).first.toLowerCase();
  }

  /// The voices listed: this language's when there are many, sorted.
  List<ForkTtsVoice> _pick() {
    final all = widget.voices ?? const <ForkTtsVoice>[];
    final lang = _language;
    var shown = _allLanguages || all.length <= 20
        ? all
        : all.where((v) => v.locale.toLowerCase().startsWith(lang)).toList();
    if (shown.isEmpty) shown = all;
    return [...shown]..sort((a, b) {
        final l = a.locale.compareTo(b.locale);
        return l != 0 ? l : a.label.compareTo(b.label);
      });
  }

  Future<void> _set(ForkTtsChoice c) async {
    final v = c.voice;
    if (v != null && v != _choice.voice) unawaited(ForkTtsSettings.noteVoice(c.engine, v.id));
    setState(() => _choice = c);
    await widget.onChanged(c, widget.itemId != null && _forBook);
  }

  Future<void> _preview(ForkTtsVoice v) async {
    await widget.beforePreview?.call();
    try {
      await widget.engine.preview(v, widget.sample);
    } catch (e) {
      debugPrint('[TTS] preview failed: $e');
    }
  }

  /// One voice, as one line: its name and language. The one in use is lit
  /// with a check; the others offer a sample.
  Widget _voiceRow(ForkTtsVoice v, ColorScheme cs, TextTheme tt) {
    final on = v == _choice.voice;
    final fg = on ? cs.primary : cs.onSurface;
    final name = [v.label, v.locale].where((s) => s.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: on ? cs.primary.withValues(alpha: 0.16) : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: on ? null : () => _set(_choice.copyWith(voice: v)),
          child: Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyMedium?.copyWith(color: fg)),
                ),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: on
                      ? Icon(Icons.check_rounded, size: 20, color: cs.primary)
                      : IconButton(
                          tooltip: 'Play a sample',
                          icon: Icon(Icons.play_arrow_rounded, size: 20, color: cs.onSurfaceVariant),
                          onPressed: () => _preview(v),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final speed = _dragSpeed ?? _choice.speed;
    final all = _shown;
    final short = _short;
    final more = (widget.voices?.length ?? 0) > short.length;
    final Widget list;
    if (all.isEmpty) {
      list = Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(
            widget.voices == null ? 'Voices could not be loaded.' : 'No voices found.',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
      );
    } else if (_expanded) {
      list = Flexible(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: all.length,
          itemBuilder: (context, i) => _voiceRow(all[i], cs, tt),
        ),
      );
    } else {
      list = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final v in short) _voiceRow(v, cs, tt),
          if (more)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _expanded = true),
                icon: const Icon(Icons.expand_more_rounded, size: 20),
                label: Text('All ${widget.voices!.length} voices'),
              ),
            ),
        ],
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('Voice', style: tt.titleMedium)),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
            ),
            if (widget.showSpeed) ...[
              const SizedBox(height: 4),
              Text('Speed ${speed.toStringAsFixed(1)}x',
                  style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
              Slider(
                value: speed,
                min: ForkTtsSettings.minSpeed,
                max: ForkTtsSettings.maxSpeed,
                divisions: 25,
                label: '${speed.toStringAsFixed(1)}x',
                onChanged: (v) => setState(() => _dragSpeed = v),
                onChangeEnd: (v) {
                  _dragSpeed = null;
                  _set(_choice.copyWith(speed: ForkTtsSettings.clampSpeed(v)));
                },
              ),
            ],
            SizedBox(
              height: 36,
              child: Row(
                children: [
                  Expanded(
                    child: Text('Voices',
                        style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                  ),
                  if (_expanded && _choice.engine == ForkTtsEngineKind.device)
                    TextButton(
                      onPressed: () => setState(() {
                        _allLanguages = !_allLanguages;
                        _shown = _pick();
                      }),
                      child: Text(_allLanguages ? 'This language' : 'All languages'),
                    ),
                ],
              ),
            ),
            list,
            if (widget.itemId != null) ...[
              const SizedBox(height: 12),
              // As the reader's settings sheet has it.
              Center(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    Text('Applies to', style: tt.labelMedium),
                    forkReaderChoices<bool>(
                      compact: true,
                      colors: cs,
                      selected: _forBook,
                      choices: const [(false, 'All books', null), (true, 'This book', null)],
                      onSelected: (v) {
                        setState(() => _forBook = v);
                        widget.onChanged(_choice, v);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
