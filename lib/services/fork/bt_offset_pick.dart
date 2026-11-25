/// Fork: which sync offset a pair of Bluetooth earbuds gets.
///
/// Each pair keeps its own offset once it has one. A pair seen for the first
/// time starts from the delay Android reports for it, except on the very
/// first pair after this feature arrives, where a hand-tuned offset from
/// before is kept rather than thrown away.
class ForkBtOffsetPick {
  const ForkBtOffsetPick(this.ms, {required this.isNew});

  final int ms;

  /// True when [ms] was just worked out for this pair and should be saved.
  final bool isNew;
}

/// The key a Bluetooth output is remembered by, or null if it has no name or
/// address to tell it apart.
String? forkBtDeviceKey(String? name, String? address) {
  final n = (name ?? '').trim();
  final a = (address ?? '').trim();
  if (n.isEmpty && a.isEmpty) return null;
  return '$n|$a';
}

/// The offset for [device], from the [saved] per-pair offsets, the current
/// Bluetooth offset [current], and the delay Android reports ([reportedMs],
/// below 0 when unknown). Null [device] keeps [current]. [adopt] (the switch
/// was just turned on) keeps [current] for this pair, since it may have been
/// tuned by hand while the switch was off.
ForkBtOffsetPick forkPickBtOffset({
  required String? device,
  required Map<String, int> saved,
  required int current,
  required int reportedMs,
  bool adopt = false,
}) {
  if (device == null) return ForkBtOffsetPick(current, isNew: false);
  if (adopt) return ForkBtOffsetPick(current, isNew: true);
  final known = saved[device];
  if (known != null) return ForkBtOffsetPick(known, isNew: false);
  if (saved.isEmpty && current != 0) {
    return ForkBtOffsetPick(current, isNew: true);
  }
  // Android's figure is a delay, so never negative; past a second it is not
  // one Bluetooth earbuds have, and the sync buttons can still go further.
  final ms = reportedMs < 0 ? current : reportedMs.clamp(0, 1000);
  return ForkBtOffsetPick(ms, isNew: true);
}
