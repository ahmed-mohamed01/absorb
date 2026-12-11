import Foundation

// Fork-owned: Lectern's widget signals. Darwin notifications are seen by
// every app on the device, so with upstream's names the official Absorb
// app's widget would also play, pause or skip in Lectern. Upstream code keeps
// its names; posting and observing pass through these two, so only the wire
// name changes.

private let upstreamPrefix = "com.barnabas.absorb."
private let lecternPrefix = "com.ahmed.lectern."

/// The name actually posted and observed for upstream's [name].
public func forkLecternSignal(_ name: String) -> String {
  name.hasPrefix(upstreamPrefix)
    ? lecternPrefix + name.dropFirst(upstreamPrefix.count) : name
}

/// Upstream's name for a received Lectern [name], so upstream's checks match.
public func forkUpstreamSignal(_ name: String) -> String {
  name.hasPrefix(lecternPrefix)
    ? upstreamPrefix + name.dropFirst(lecternPrefix.count) : name
}
