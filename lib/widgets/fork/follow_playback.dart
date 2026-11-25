import 'package:flutter/widgets.dart';

/// A book or episode's key: `itemId`, or `itemId-episodeId`. Null without
/// an item.
String? forkItemKey(String? itemId, String? episodeId) =>
    itemId == null ? null : (episodeId == null ? itemId : '$itemId-$episodeId');

/// [forkItemKey] of an item map, its episode from `recentEpisode`.
/// Falls back to a compound Absorbing key (`showUUID-episodeId`), as the
/// card's own `_episodeId` does.
String forkItemKeyOf(Map<String, dynamic> item) {
  var episode = (item['recentEpisode'] as Map<String, dynamic>?)?['id'] as String?;
  final absKey = item['_absorbingKey'] as String?;
  if (episode == null && absKey != null && absKey.length > 36) episode = absKey.substring(37);
  return forkItemKey(item['id'] as String? ?? '', episode)!;
}

/// The full player's card, following playback: when [playback] moves to
/// another book or episode, the card is rebuilt for it ([playing]) in the
/// same frame, so the player never closes or shows an empty frame in
/// between. Only a change of what is playing moves it: the item it opened
/// on ([item]) stays until then, and with nothing loaded ([playingKey]
/// null) it stays too, for the card to close the player as upstream's does.
class ForkFollowPlayback extends StatefulWidget {
  final Listenable playback;
  final String? Function() playingKey;
  final Map<String, dynamic> item;
  final Map<String, dynamic>? Function() playing;
  final Widget Function(Map<String, dynamic> item) builder;

  const ForkFollowPlayback({
    super.key,
    required this.playback,
    required this.playingKey,
    required this.item,
    required this.playing,
    required this.builder,
  });

  @override
  State<ForkFollowPlayback> createState() => _ForkFollowPlaybackState();
}

class _ForkFollowPlaybackState extends State<ForkFollowPlayback> {
  late Map<String, dynamic> _item = widget.item;
  String? _playingKey;

  @override
  void initState() {
    super.initState();
    _playingKey = widget.playingKey();
    widget.playback.addListener(_onPlayback);
  }

  @override
  void dispose() {
    widget.playback.removeListener(_onPlayback);
    super.dispose();
  }

  void _onPlayback() {
    final key = widget.playingKey();
    if (key == _playingKey) return;
    _playingKey = key;
    if (key == null || key == forkItemKeyOf(_item) || !mounted) return;
    final next = widget.playing();
    if (next == null) return;
    setState(() => _item = next);
  }

  @override
  Widget build(BuildContext context) => widget.builder(_item);
}
