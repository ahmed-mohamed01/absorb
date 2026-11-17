import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../services/api_service.dart';

// Fork-owned: the small book cover fork lists share (Activity, Stats rows,
// Recent sessions). Decoded at three times its shown width.

/// The same provider everywhere, so a cover readied before a screen shows is
/// the one it draws. [slot] 'ebook' asks for the ebook's own cover.
ImageProvider forkSmallCoverImage(
  ApiService api,
  String bookId,
  double width, {
  String? slot,
}) => ResizeImage(
  CachedNetworkImageProvider(
    api.getCoverUrl(bookId, width: 200, coverSlot: slot),
    headers: api.mediaHeaders,
  ),
  width: (width * 3).round(),
);

/// A cover in a rounded frame. No fade: a cover is there or its frame is.
class ForkSmallCover extends StatelessWidget {
  const ForkSmallCover({
    super.key,
    required this.api,
    required this.bookId,
    required this.width,
    required this.height,
    this.slot,
    this.radius = 4,
    this.fallbackIcon = Icons.book_rounded,
    this.background,
  });

  final ApiService? api;
  final String? bookId;
  final double width;
  final double height;

  /// 'ebook' for the ebook's own cover.
  final String? slot;
  final double radius;

  /// Shown when there is no cover. Null leaves the frame empty.
  final IconData? fallbackIcon;

  /// The frame's colour. Defaults to the surface's highest container.
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final api = this.api;
    final id = bookId;
    final icon = fallbackIcon;
    final fallback = icon == null
        ? const SizedBox.shrink()
        : Icon(
            icon,
            size: 18,
            color: cs.onSurfaceVariant.withValues(alpha: 0.4),
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: width,
        height: height,
        color: background ?? cs.surfaceContainerHighest,
        child: api == null || id == null || id.isEmpty
            ? fallback
            : Image(
                image: forkSmallCoverImage(api, id, width, slot: slot),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}
