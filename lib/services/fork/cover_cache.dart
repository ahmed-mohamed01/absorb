import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import 'newest_first_file_service.dart';

// The grid tiles and book cards reach the offline dimming through this import.
export '../../widgets/fork/offline_unplayable.dart';

/// Disk cache for book, series and author art in grids and shelves.
///
/// cached_network_image's default cache keeps 200 files. A library of a few
/// hundred books (series tiles show up to three covers each) churns through
/// that in one scroll, so covers seen half an hour earlier were evicted and
/// fetched again while scrolling, through the media proxy on the UI isolate.
/// Thumbnails run a few dozen KB, so this cap sits around 100-150 MB at most.
class CoverCache {
  CoverCache._();

  /// What a cover is cached under: its URL, less the BookOrbit media
  /// proxy's address. That address carries the proxy's port, which changes
  /// when Android takes the socket away while the app is in the background;
  /// keyed by the full URL, every cover in the library then counted as new
  /// and went back to its placeholder until it downloaded again.
  static String keyFor(String url) => url.replaceFirst(_proxy, 'bookorbit-proxy');

  static final _proxy = RegExp(r'^http://127\.0\.0\.1:\d+/[0-9a-f]+');

  static final CacheManager instance = CacheManager(Config(
    'absorbCovers',
    stalePeriod: const Duration(days: 60),
    maxNrOfCacheObjects: 3000,
    // The covers on screen download before the ones scrolled past.
    fileService: NewestFirstFileService(),
  ));

  /// Makes this the cache every `CachedNetworkImage` without its own uses, so
  /// a cover the grid has is on disk for the Home cards, the book sheet and
  /// the player too, instead of fetched again into the 200-file default.
  static void useEverywhere() => CachedNetworkImageProvider.defaultCacheManager = instance;
}
