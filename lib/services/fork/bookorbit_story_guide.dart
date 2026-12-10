part of '../api_service.dart';

sealed class StoryGuideFetch {
  const StoryGuideFetch();
}

final class GuideFresh extends StoryGuideFetch {
  const GuideFresh(this.bytes, this.etag);

  final Uint8List bytes;
  final String etag;
}

final class GuideNotModified extends StoryGuideFetch {
  const GuideNotModified();
}

final class GuideMissing extends StoryGuideFetch {
  const GuideMissing(this.reason);

  final String reason;
}

final class GuideUnreachable extends StoryGuideFetch {
  const GuideUnreachable();
}

extension ForkStoryGuideApi on BookOrbitApiService {
  Future<StoryGuideFetch> storyGuide(String fileId, {String? etag}) async {
    if (!RegExp(r'^[0-9]+$').hasMatch(fileId)) return const GuideUnreachable();
    try {
      final response = await _storyGuideResponse(fileId, etag);
      switch (response.statusCode) {
        case 200:
          final tag = response.headers['etag'];
          if (tag == null || tag.isEmpty) return const GuideUnreachable();
          return GuideFresh(response.bodyBytes, tag);
        case 304:
          return const GuideNotModified();
        case 403:
          return const GuideMissing('forbidden');
        case 404:
          return GuideMissing(_storyGuideMissingReason(response.bodyBytes));
        default:
          return const GuideUnreachable();
      }
    } catch (_) {
      return const GuideUnreachable();
    }
  }

  Future<http.Response> _storyGuideResponse(String fileId, String? etag) =>
      _authGet(
        _boUri('/story-guide-content/files/$fileId', {'format': 1}),
        headers: etag == null ? null : {..._headers, 'If-None-Match': etag},
        timeout: BookOrbitApiService._timeout,
      );
}

Map<String, dynamic>? _storyGuideJson(Uint8List bytes) {
  final value = jsonDecode(utf8.decode(bytes));
  return value is Map<String, dynamic> ? value : null;
}

String _storyGuideMissingReason(Uint8List bytes) {
  try {
    final json = _storyGuideJson(bytes);
    final reason = json?['reason'];
    if (reason is String) return reason;
    // BookOrbit's own error body (a deleted book file): a real miss.
    if (json?['statusCode'] == 404) return 'not-found';
  } on FormatException {
    // Not JSON: a proxy's page, not BookOrbit's answer.
  }
  return 'unknown';
}

sealed class StoryRecapFetch {
  const StoryRecapFetch();
}

final class RecapFresh extends StoryRecapFetch {
  const RecapFresh(this.json);

  final Map<String, dynamic> json;
}

/// 403 or 404: the user cannot read this file, so nothing should show.
final class RecapDenied extends StoryRecapFetch {
  const RecapDenied();
}

final class RecapUnreachable extends StoryRecapFetch {
  const RecapUnreachable();
}

// The server may wait on a model for "Where you stopped"; hanging up early
// aborts that call and throws its answer away.
const _storyRecapTimeout = Duration(seconds: 120);

extension ForkStoryRecapApi on BookOrbitApiService {
  Future<StoryRecapFetch> storyRecap(
    String fileId, {
    required bool stop,
  }) async {
    if (!RegExp(r'^[0-9]+$').hasMatch(fileId)) return const RecapUnreachable();
    try {
      final response = await _authGet(
        _boUri('/story-guide-content/files/$fileId/recap', {
          'stop': stop ? 1 : 0,
        }),
        timeout: _storyRecapTimeout,
      );
      switch (response.statusCode) {
        case 200:
          final json = _storyGuideJson(response.bodyBytes);
          return json == null ? const RecapUnreachable() : RecapFresh(json);
        case 403:
        case 404:
          return const RecapDenied();
        default:
          return const RecapUnreachable();
      }
    } catch (_) {
      return const RecapUnreachable();
    }
  }
}

/// A Reading Guide reply: the HTTP status (0 when the server could not be
/// reached), the decoded body when it was JSON, and the ETag.
typedef StoryGuideReply = ({int code, Object? json, String? etag});

const StoryGuideReply _storyGuideUnreachable = (
  code: 0,
  json: null,
  etag: null,
);

/// Building a guide from Absorb's book page, for the ebook file the page
/// opens (`fileId` is its `ino`). The server would otherwise pick its own
/// main file, which for a read-along book is not the one Absorb reads.
extension ForkStoryGuideBuildApi on BookOrbitApiService {
  /// Null when the server's features couldn't be read (offline, timed out),
  /// so a cached card isn't taken down for a server that may have them.
  Future<bool?> storyGuidesAvailable() async {
    try {
      final features = await _features();
      final origin = ApiService._originOf(_cleanBaseUrl) ?? _cleanBaseUrl;
      if (!BookOrbitApiService._serverFeatures.containsKey(origin)) return null;
      return features.contains('story-guides');
    } catch (_) {
      return null;
    }
  }

  Future<StoryGuideReply> storyGuideStatus(
    int bookId,
    int fileId, {
    String? etag,
  }) async {
    try {
      final response = await _authGet(
        _boUri('/books/$bookId/story-guide', {'fileId': '$fileId'}),
        headers: etag == null ? null : {..._headers, 'If-None-Match': etag},
        timeout: BookOrbitApiService._timeout,
      );
      if (response.statusCode == 304) {
        return (code: 304, json: null, etag: etag);
      }
      return _storyGuideReply(response);
    } catch (_) {
      return _storyGuideUnreachable;
    }
  }

  /// [kind] is `build`, `update` (redo what improved, keep fixes) or
  /// `rebuild` (from scratch).
  Future<StoryGuideReply> startStoryGuide(
    int bookId,
    int fileId, {
    String kind = 'build',
  }) => _storyGuidePost('/books/$bookId/story-guide', {
    'kind': kind,
    'fileId': fileId,
  });

  Future<bool> supportsStoryGuideCopies() async =>
      (await _features()).contains('story-guide-copies');

  /// Fixes made for everyone stay unless [keepFixes] is false.
  Future<StoryGuideReply> deleteStoryGuide(
    int bookId,
    int fileId, {
    required bool keepFixes,
    bool? copiesSupported,
  }) async {
    try {
      if (copiesSupported == null) {
        final info = await _authGet(
          _boUri('/app-info'),
          timeout: BookOrbitApiService._timeout,
        );
        final app = info.statusCode == 200
            ? _storyGuideJson(info.bodyBytes)
            : null;
        if (app == null) return _storyGuideUnreachable;
        final features = app['features'];
        copiesSupported =
            features is List && features.contains('story-guide-copies');
      }
      return _storyGuideReply(
        await _authDelete(
          _boUri('/books/$bookId/story-guide', {
            'fileId': '$fileId',
            'fixes': keepFixes ? 'keep' : 'delete',
            if (copiesSupported) 'copies': 'this',
          }),
          timeout: BookOrbitApiService._timeout,
        ),
      );
    } catch (_) {
      return _storyGuideUnreachable;
    }
  }

  Future<StoryGuideReply> retryStoryGuide(int bookId, int fileId) =>
      _storyGuidePost('/books/$bookId/story-guide/retry', {'fileId': fileId});

  Future<StoryGuideReply> cancelStoryGuide(int bookId, int fileId) =>
      _storyGuidePost('/books/$bookId/story-guide/cancel', {'fileId': fileId});

  Future<StoryGuideReply> _storyGuidePost(String path, Object body) async {
    try {
      return _storyGuideReply(
        await _authPost(
          _boUri(path),
          body: jsonEncode(body),
          timeout: BookOrbitApiService._timeout,
        ),
      );
    } catch (_) {
      return _storyGuideUnreachable;
    }
  }
}

StoryGuideReply _storyGuideReply(http.Response response) {
  Object? json;
  try {
    json = jsonDecode(utf8.decode(response.bodyBytes));
  } on FormatException {
    json = null;
  }
  return (
    code: response.statusCode,
    json: json,
    etag: response.headers['etag'],
  );
}
