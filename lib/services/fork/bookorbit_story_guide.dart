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
    final reason = _storyGuideJson(bytes)?['reason'];
    if (reason is String) return reason;
  } on FormatException {
    // A 404 can also come from a server that predates the route.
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
