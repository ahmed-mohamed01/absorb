// Fork-owned: the cover cache's downloads, newest first. See FORK_NOTES.md.

import 'dart:async';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Downloads covers a few at a time, the most recently asked for first.
///
/// The Library loads covers mid-fling (`EagerImageScrollPhysics`), so a fast
/// scroll asks for every cover it passes. `flutter_cache_manager` fetched them
/// ten at a time in the order asked, so over mobile data the covers on screen
/// where the scroll stopped waited behind the ones flung past: a scroll of a
/// few hundred covers left the last screen on placeholders for ten seconds.
/// Newest first, the covers being looked at come next, and the rest follow.
///
/// A download keeps its slot until its body has arrived, not just its
/// headers, since the body is what fills the connection.
class NewestFirstFileService extends FileService {
  NewestFirstFileService({FileService? inner, this.width = 6, this.holdAtMost = const Duration(seconds: 60)})
      : _inner = inner ?? HttpFileService() {
    // The cache manager's own queue is first come, first served; this one
    // takes every request at once and orders them itself.
    concurrentFetches = 1 << 20;
  }

  final FileService _inner;

  /// How many downloads run at once.
  final int width;

  /// A body nobody reads gives its slot back after this.
  final Duration holdAtMost;

  int _active = 0;
  final List<Completer<void>> _waiting = [];

  /// Downloads running, then waiting.
  ({int active, int waiting}) get load => (active: _active, waiting: _waiting.length);

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) async {
    await _take();
    final FileServiceResponse response;
    try {
      response = await _inner.get(url, headers: headers);
    } catch (_) {
      _give();
      rethrow;
    }
    // Only a 200 has a body the cache manager reads.
    if (response.statusCode != 200) {
      _give();
      return response;
    }
    return _Held(response, _give, holdAtMost);
  }

  Future<void> _take() {
    if (_active < width) {
      _active++;
      return Future.value();
    }
    final turn = Completer<void>();
    _waiting.add(turn);
    return turn.future;
  }

  void _give() {
    if (_waiting.isNotEmpty) {
      _waiting.removeLast().complete();
    } else {
      _active--;
    }
  }
}

/// A response whose slot is given back once its body is done with.
class _Held implements FileServiceResponse {
  _Held(this._response, void Function() give, Duration holdAtMost) {
    _give = () {
      if (_given) return;
      _given = true;
      _timer.cancel();
      give();
    };
    _timer = Timer(holdAtMost, _give);
  }

  final FileServiceResponse _response;
  late final void Function() _give;
  late final Timer _timer;
  bool _given = false;

  @override
  Stream<List<int>> get content async* {
    try {
      yield* _response.content;
    } finally {
      _give();
    }
  }

  @override
  int? get contentLength => _response.contentLength;
  @override
  int get statusCode => _response.statusCode;
  @override
  DateTime get validTill => _response.validTill;
  @override
  String? get eTag => _response.eTag;
  @override
  String get fileExtension => _response.fileExtension;
}
