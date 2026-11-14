import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../services/api_service.dart';
import '../../services/reader_font_service.dart';
import '../adaptive_modal.dart';
import '../overlay_toast.dart';

// Fork-owned: the e-reader's font picker. The Text tab's "Aa" tiles for the
// fonts on this device and the More sheet listing every font to fetch,
// BookOrbit's included. See FORK_NOTES.md.

const _kBookDefault = 'Book default';
const _kYours = 'Your fonts';
const _kServer = 'Server fonts';
const _kOnline = 'Online fonts';
const _kServerFailed = "Couldn't load the server's fonts";
const _kServerEmpty = 'No fonts on the server yet';

/// An "Aa" tile drawn in each font on this device, then More.
class ForkFontPreviewGrid extends StatelessWidget {
  const ForkFontPreviewGrid({super.key, required this.selectedId, required this.onSelect, required this.onMore});

  final String selectedId;
  final Future<void> Function(String id) onSelect;
  final Future<void> Function() onMore;

  @override
  Widget build(BuildContext context) {
    final svc = ReaderFontService();
    return ListenableBuilder(
      listenable: svc,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        final tt = Theme.of(context).textTheme;
        final l = AppLocalizations.of(context)!;
        Widget tile({
          required Widget sample,
          required String label,
          required bool selected,
          required VoidCallback onTap,
        }) {
          return Material(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(
                color: selected ? cs.primary : cs.outlineVariant.withValues(alpha: 0.5),
                width: selected ? 2 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(height: 34, child: Center(child: sample)),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(
                        color: selected ? cs.onSurface : cs.onSurfaceVariant,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final fonts = [...kBuiltinReaderFonts, ...svc.installedFonts];
        final tiles = <Widget>[
          for (final f in fonts)
            tile(
              sample: Text(
                'Aa',
                style: TextStyle(fontFamily: f.previewFamily, fontSize: 26, height: 1.1, color: cs.onSurface),
              ),
              label: f.id == 'original' ? _kBookDefault : f.label,
              selected: f.id == selectedId,
              onTap: () => onSelect(f.id),
            ),
          tile(
            sample: Icon(Icons.more_horiz_rounded, size: 26, color: cs.onSurface),
            label: l.more,
            selected: false,
            onTap: onMore,
          ),
        ];
        return LayoutBuilder(
          builder: (context, c) {
            const gap = 10.0;
            final cols = c.maxWidth >= 520 ? 4 : 3;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [for (final t in tiles) SizedBox(width: w, child: t)],
            );
          },
        );
      },
    );
  }
}

/// Every font there is to fetch: the account's own BookOrbit uploads, the
/// server's fonts and the online set. Picking one fetches it if needed and
/// sets it on the page behind, so it can be judged in place before Done.
Future<void> showForkFontSheet(
  BuildContext context, {
  required ApiService? api,
  required String Function() selectedId,
  required Future<void> Function(String id) onSelect,
}) async {
  final cs = Theme.of(context).colorScheme;
  final tt = Theme.of(context).textTheme;
  final svc = ReaderFontService();
  await svc.load();
  unawaited(svc.refreshCatalog(api));
  if (!context.mounted) return;
  final bookOrbit = api?.isBookOrbit == true;
  await showAdaptiveActionMenu(
    context: context,
    backgroundColor: cs.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    desktopScrollWrap: false,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
        child: StatefulBuilder(
          builder: (ctx, setPickState) => ListenableBuilder(
            listenable: svc,
            builder: (ctx, _) {
              final l = AppLocalizations.of(ctx)!;
              Widget row(ReaderFont f) {
                final selected = f.id == selectedId();
                final installed = svc.isInstalled(f.id);
                final downloading = svc.isDownloading(f.id);
                return InkWell(
                  onTap: downloading
                      ? null
                      : () async {
                          if (!installed && !await svc.download(f)) {
                            if (context.mounted) {
                              showOverlayToast(
                                context,
                                l.readerFontDownloadFailed(f.label),
                                icon: Icons.error_outline_rounded,
                              );
                            }
                            return;
                          }
                          await onSelect(f.id);
                          if (ctx.mounted) setPickState(() {});
                        },
                  child: Container(
                    color: selected ? cs.onSurface.withValues(alpha: 0.06) : null,
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.only(left: 16, right: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            f.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodyLarge?.copyWith(color: cs.onSurface),
                          ),
                        ),
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(
                            child: downloading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : selected
                                ? Icon(Icons.check_rounded, color: cs.primary)
                                : installed
                                ? IconButton(
                                    icon: Icon(Icons.delete_outline_rounded, size: 20, color: cs.onSurfaceVariant),
                                    tooltip: l.readerFontRemove,
                                    onPressed: () => svc.remove(f.id),
                                  )
                                : Icon(Icons.download_rounded, size: 20, color: cs.primary),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              Widget group(List<Widget> rows) => Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.4)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < rows.length; i++) ...[
                      if (i > 0) Divider(height: 1, indent: 16, color: cs.outlineVariant.withValues(alpha: 0.4)),
                      rows[i],
                    ],
                  ],
                ),
              );

              Widget header(String text) => Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Text(
                  text,
                  style: tt.titleSmall?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
                ),
              );

              Widget note(Widget child) => group([
                Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.centerLeft,
                  child: child,
                ),
              ]);

              final mine = [
                for (final f in svc.bookOrbitFonts)
                  if (f.source == ReaderFontSource.mine) f,
              ];
              final server = [
                for (final f in svc.bookOrbitFonts)
                  if (f.source == ReaderFontSource.server) f,
              ];
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 8),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: cs.onSurface.withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  SizedBox(
                    height: 52,
                    width: double.infinity,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Text(
                          l.readerFont,
                          style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: cs.onSurface),
                        ),
                        Positioned(
                          right: 8,
                          child: TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(l.done)),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: 16),
                      children: [
                        if (mine.isNotEmpty) ...[
                          header(_kYours),
                          group([for (final f in mine) row(f)]),
                        ],
                        if (bookOrbit) ...[
                          header(_kServer),
                          if (server.isNotEmpty)
                            group([for (final f in server) row(f)])
                          else if (svc.refreshing)
                            note(
                              const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                            )
                          else if (svc.refreshFailed)
                            note(Text(_kServerFailed, style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)))
                          else
                            note(Text(_kServerEmpty, style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant))),
                        ],
                        header(_kOnline),
                        group([for (final f in kDownloadableReaderFonts) row(f)]),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}
