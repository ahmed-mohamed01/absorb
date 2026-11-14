import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Disk cache for book, series and author art in grids and shelves.
///
/// cached_network_image's default cache keeps 200 files. A library of a few
/// hundred books (series tiles show up to three covers each) churns through
/// that in one scroll, so covers seen half an hour earlier were evicted and
/// fetched again while scrolling, through the media proxy on the UI isolate.
/// Thumbnails run a few dozen KB, so this cap sits around 100-150 MB at most.
class CoverCache {
  CoverCache._();

  static final CacheManager instance = CacheManager(Config(
    'absorbCovers',
    stalePeriod: const Duration(days: 60),
    maxNrOfCacheObjects: 3000,
  ));
}
