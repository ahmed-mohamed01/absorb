// Fork-owned: small pure-Dart caches behind the BookOrbit request hooks in
// bookorbit_perf.dart. No Flutter, no I/O, so they are unit-tested on their
// own. See FORK_NOTES.md.

import 'dart:async';
import 'dart:collection';

export 'shared_http_client.dart';

/// Joins identical concurrent requests: the second caller of [run] for a key
/// that is still in flight gets the first caller's future instead of a second
/// request. Nothing is kept once the future completes.
class InFlightJoin<K> {
  final Map<K, Future<Object?>> _inFlight = {};

  int get pending => _inFlight.length;

  Future<T> run<T>(K key, Future<T> Function() load) {
    final hit = _inFlight[key];
    if (hit != null) return hit.then((v) => v as T);
    final future = load();
    _inFlight[key] = future;
    // The joiners get the error through their own copies of the future.
    future.whenComplete(() {
      if (identical(_inFlight[key], future)) _inFlight.remove(key);
    }).ignore();
    return future;
  }

  /// Stops joining requests already in flight, so one started for a signed-out
  /// account is never handed to the next account asking the same URL.
  void clear() => _inFlight.clear();
}

/// A map that forgets its oldest entries past [capacity]; a read moves the
/// entry to the back so what is in use stays.
class BoundedMap<K, V> {
  BoundedMap(this.capacity);
  final int capacity;
  final LinkedHashMap<K, V> _map = LinkedHashMap();

  int get length => _map.length;

  V? operator [](K key) {
    final v = _map.remove(key);
    if (v == null) return null;
    _map[key] = v;
    return v;
  }

  void operator []=(K key, V value) {
    _map.remove(key);
    _map[key] = value;
    while (_map.length > capacity) {
      _map.remove(_map.keys.first);
    }
  }

  /// Oldest first; reading through it does not move anything.
  Iterable<V> get values => _map.values;

  void remove(K key) => _map.remove(key);
  void removeWhere(bool Function(K key, V value) test) => _map.removeWhere(test);
  void clear() => _map.clear();
}

/// Remembers that something was missing for a while, so the same miss is not
/// asked for again right away.
class MissMemo<K> {
  MissMemo(this.ttl, {DateTime Function()? now}) : _now = now ?? DateTime.now;
  final Duration ttl;
  final DateTime Function() _now;
  final Map<K, DateTime> _at = {};

  void add(K key) => _at[key] = _now();

  bool contains(K key) {
    final at = _at[key];
    if (at == null) return false;
    if (_now().difference(at) >= ttl) {
      _at.remove(key);
      return false;
    }
    return true;
  }

  void remove(K key) => _at.remove(key);
  void clear() => _at.clear();
}

/// Responses started ahead of the reads that will want them. Each is handed
/// to every [take] of its key until it is older than [ttl], so the reads a
/// book's sheet makes from several places share one request. The owner
/// [clear]s it on every write, so a read made after a write is never served
/// from before it. The keys started for one owner are dropped together.
class WarmResponses<K> {
  WarmResponses(this.ttl, {DateTime Function()? now}) : _now = now ?? DateTime.now;
  final Duration ttl;
  final DateTime Function() _now;
  final Map<K, ({DateTime at, Future<Object?> value})> _byKey = {};
  final Map<String, List<K>> _byOwner = {};

  int get length => _byKey.length;

  /// The warm future for [key] if one is young enough, else [start]'s.
  Future<Object?> put(String owner, K key, Future<Object?> Function() start) {
    final existing = _byKey[key];
    if (existing != null && _now().difference(existing.at) < ttl) return existing.value;
    final value = start();
    _byKey[key] = (at: _now(), value: value);
    (_byOwner[owner] ??= []).add(key);
    value.then<void>((_) {}, onError: (Object _) {});
    return value;
  }

  /// The warm response for [key], or null when there is none young enough.
  Future<Object?>? take(K key) {
    final hit = _byKey[key];
    if (hit == null) return null;
    if (_now().difference(hit.at) >= ttl) {
      _byKey.remove(key);
      return null;
    }
    return hit.value;
  }

  /// Forgets [owner]'s keys, or only those started at least [olderThan] ago.
  void drop(String owner, {Duration? olderThan}) {
    final keys = _byOwner[owner];
    if (keys == null) return;
    keys.removeWhere((k) {
      final hit = _byKey[k];
      final old = hit == null || olderThan == null || _now().difference(hit.at) >= olderThan;
      if (old) _byKey.remove(k);
      return old;
    });
    if (keys.isEmpty) _byOwner.remove(owner);
  }

  void clear() {
    _byKey.clear();
    _byOwner.clear();
  }
}

/// Who wants to know when the BookOrbit caches are cleared (sign-out, account
/// switch), without the service library importing them.
class ForkCacheClears {
  static final List<void Function()> _listeners = [];

  static void listen(void Function() onClear) {
    if (!_listeners.contains(onClear)) _listeners.add(onClear);
  }

  static void run() {
    for (final l in List.of(_listeners)) {
      l();
    }
  }
}

/// Every read-aloud job status BookOrbit answers, whoever asked for it (the
/// position sync controller or upstream's File info panel), so a controller
/// follows a job it didn't start or poll itself.
class ForkReadAloudJobs {
  static final StreamController<Map<String, dynamic>> _updates = StreamController.broadcast();

  static Stream<Map<String, dynamic>> get updates => _updates.stream;

  static void add(Map<String, dynamic> job) => _updates.add(job);
}
