import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../services/api_service.dart';

// Fork-owned: a Recent sessions row on the Stats screen, drawn like Activity's
// session rows: the book's cover (an ebook's own, portrait), the title, and a
// facts line with how it was spent, when and for how long. No card
// (see FORK_NOTES.md).

class ForkStatsSessionRow extends StatelessWidget {
  const ForkStatsSessionRow({
    super.key,
    required this.api,
    required this.session,
    required this.title,
    this.author = '',
    required this.facts,
    required this.onTap,
  });

  final ApiService? api;
  final Map<String, dynamic> session;
  final String title;

  /// Shown dimmed after the title: "Mavericks · Craig Alanson".
  final String author;

  /// "Reading · 2h ago · 25m", say.
  final String facts;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final reading = session['mediaPlayer'] == ApiService.readingMediaPlayer;
    final id = session['libraryItemId'] as String?;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          SizedBox(
            width: 44,
            child: Center(child: _cover(cs, id, reading)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(
                  TextSpan(text: title, children: [
                    if (author.isNotEmpty)
                      TextSpan(
                          text: ' · $author',
                          style: TextStyle(fontWeight: FontWeight.w400, color: cs.onSurfaceVariant)),
                  ]),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              Row(children: [
                Icon(reading ? Icons.menu_book_rounded : Icons.headphones_rounded,
                    size: 14, color: cs.onSurfaceVariant),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(facts,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ),
              ]),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, size: 20, color: cs.onSurfaceVariant),
        ]),
      ),
    );
  }

  Widget _cover(ColorScheme cs, String? id, bool reading) {
    final fallback = Icon(reading ? Icons.menu_book_rounded : Icons.book_rounded,
        size: 18, color: cs.onSurfaceVariant.withValues(alpha: 0.4));
    final api = this.api;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Container(
        width: reading ? 31 : 44,
        height: 44,
        color: cs.surfaceContainerHighest,
        child: api == null || id == null || id.isEmpty
            ? fallback
            : Image(
                image: ResizeImage(
                  CachedNetworkImageProvider(
                    api.getCoverUrl(id, width: 200, coverSlot: reading ? 'ebook' : null),
                    headers: api.mediaHeaders,
                  ),
                  width: reading ? 93 : 132,
                ),
                gaplessPlayback: true,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}
