import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../l10n/app_localizations.dart';
import '../../services/api_service.dart';
import '../../services/fork/reader_font_service.dart';
import '../adaptive_modal.dart';
import '../expressive.dart';
import '../overlay_toast.dart';

const _kBookDefault = 'Book default';
const _kBuiltIn = 'Built-in fonts';
const _kYours = 'Your fonts';
const _kServer = 'Server fonts';
const _kOnline = 'Online fonts';
const _kServerFailed = "Couldn't load the server's fonts";
const _kServerEmpty = 'No fonts on the server yet';

/// Every font there is to fetch: the account's own BookOrbit uploads, the
/// server's fonts and the online set. Picking one fetches it if needed and
/// applies it to the reader and the preview above the list.
Future<void> showForkFontSheet(
  BuildContext context, {
  required ApiService? api,
  required String Function() selectedId,
  required Future<void> Function(String id) onSelect,
  required ThemeData theme,
  required ReaderFontLabelRenderer renderLabel,
  required Widget Function(double maxHeight) buildPreview,
}) async {
  final cs = theme.colorScheme;
  final tt = theme.textTheme;
  final svc = ReaderFontService();
  unawaited(
    svc.refreshCatalog(api).catchError((Object error) {
      debugPrint('[ReaderFont] Could not load font catalog: $error');
    }),
  );
  var selecting = false;
  final bookOrbit = api?.isBookOrbit == true;
  await showAdaptiveActionMenu(
    context: context,
    backgroundColor: cs.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    desktopScrollWrap: false,
    builder: (ctx) => Theme(
      data: theme,
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: StatefulBuilder(
            builder: (ctx, setPickState) => ListenableBuilder(
              listenable: svc,
              builder: (ctx, _) {
                final l = AppLocalizations.of(ctx)!;
                Widget row(ReaderFont f) {
                  final selected = f.id == selectedId();
                  final installed = !f.downloadable || svc.isInstalled(f.id);
                  final downloading = svc.isDownloading(f.id);
                  final removable =
                      f.downloadable && installed && !selected && !downloading;
                  final tile = Semantics(
                    selected: selected,
                    child: InkWell(
                      onTap: selecting || downloading
                          ? null
                          : () async {
                              setPickState(() => selecting = true);
                              try {
                                if (!installed && !await svc.download(f)) {
                                  if (ctx.mounted) {
                                    showOverlayToast(
                                      ctx,
                                      l.readerFontDownloadFailed(f.label),
                                      icon: Icons.error_outline_rounded,
                                    );
                                  }
                                  return;
                                }
                                if (ctx.mounted) await onSelect(f.id);
                              } finally {
                                if (ctx.mounted)
                                  setPickState(() => selecting = false);
                              }
                            },
                      child: Container(
                        color: selected
                            ? cs.onSurface.withValues(alpha: 0.06)
                            : null,
                        constraints: const BoxConstraints(minHeight: 52),
                        padding: const EdgeInsets.only(left: 16, right: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: ForkReaderFontLabel(
                                font: f,
                                text: f.id == 'original'
                                    ? _kBookDefault
                                    : f.label,
                                style:
                                    tt.bodyLarge?.copyWith(
                                      color: cs.onSurface,
                                      fontFamily: installed
                                          ? f.previewFamily
                                          : null,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : null,
                                    ) ??
                                    TextStyle(color: cs.onSurface),
                                render: renderLabel,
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
                                        child: AdaptiveSpinner(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : selected
                                    ? Icon(
                                        Icons.check_rounded,
                                        color: cs.primary,
                                      )
                                    : !f.downloadable || installed
                                    ? null
                                    : Icon(
                                        Icons.download_rounded,
                                        semanticLabel: 'Download font',
                                        size: 20,
                                        color: cs.primary,
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                  if (!removable) return tile;
                  // Swipe and the accessibility action remove the same way.
                  Future<void> remove() async {
                    try {
                      await svc.remove(f.id);
                    } catch (error) {
                      debugPrint('[Fonts] Could not remove ${f.id}: $error');
                    }
                  }

                  return Dismissible(
                    key: ValueKey('font-${f.id}'),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      color: cs.error,
                      alignment: AlignmentDirectional.centerEnd,
                      padding: const EdgeInsetsDirectional.only(end: 20),
                      child: Icon(
                        Icons.delete_outline_rounded,
                        color: cs.onError,
                        semanticLabel: l.readerFontRemove,
                      ),
                    ),
                    // The row stays and offers the download again.
                    confirmDismiss: (_) async {
                      await remove();
                      return false;
                    },
                    child: Semantics(
                      customSemanticsActions: {
                        CustomSemanticsAction(label: l.readerFontRemove): () =>
                            unawaited(remove()),
                      },
                      child: tile,
                    ),
                  );
                }

                Widget group(
                  int count,
                  IndexedWidgetBuilder buildRow,
                ) => SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: DecoratedSliver(
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.4),
                      ),
                    ),
                    sliver: SliverPadding(
                      padding: const EdgeInsets.all(1),
                      sliver: SliverList.builder(
                        itemCount: count,
                        itemBuilder: (context, index) => Column(
                          children: [
                            if (index > 0)
                              Divider(
                                height: 1,
                                indent: 16,
                                color: cs.outlineVariant.withValues(alpha: 0.4),
                              ),
                            buildRow(context, index),
                          ],
                        ),
                      ),
                    ),
                  ),
                );

                Widget fonts(List<ReaderFont> entries) =>
                    group(entries.length, (_, index) => row(entries[index]));

                Widget header(String text) => SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                    child: Text(
                      text,
                      style: tt.titleSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );

                Widget note(Widget child) => group(
                  1,
                  (_, _) => Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    alignment: Alignment.centerLeft,
                    child: child,
                  ),
                );

                final mine = [
                  for (final f in svc.bookOrbitFonts)
                    if (f.source == ReaderFontSource.mine) f,
                ];
                // A font the account uploaded is listed once, under Your fonts.
                final mineLabels = {
                  for (final f in mine) f.label.toLowerCase(),
                };
                final server = [
                  for (final f in svc.bookOrbitFonts)
                    if (f.source == ReaderFontSource.server &&
                        (f.id == selectedId() ||
                            !mineLabels.contains(f.label.toLowerCase())))
                      f,
                ];
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Same handle and header as the reader settings sheet.
                    const SizedBox(height: 12),
                    Container(
                      width: 32,
                      height: 4,
                      decoration: BoxDecoration(
                        color: cs.onSurface.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l.readerFont,
                              style: tt.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: Text(l.done),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: buildPreview(
                        (MediaQuery.sizeOf(ctx).height * .2).clamp(24.0, 144.0),
                      ),
                    ),
                    Flexible(
                      child: CustomScrollView(
                        shrinkWrap: true,
                        slivers: [
                          header(_kBuiltIn),
                          fonts(kBuiltinReaderFonts),
                          if (mine.isNotEmpty) ...[
                            header(_kYours),
                            fonts(mine),
                          ],
                          if (bookOrbit) ...[
                            header(_kServer),
                            if (server.isNotEmpty)
                              fonts(server)
                            else if (svc.refreshing)
                              note(
                                const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: AdaptiveSpinner(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            else if (svc.refreshFailed)
                              note(
                                Text(
                                  _kServerFailed,
                                  style: tt.bodyMedium?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              )
                            else
                              note(
                                Text(
                                  _kServerEmpty,
                                  style: tt.bodyMedium?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                          ],
                          header(_kOnline),
                          fonts(kDownloadableReaderFonts),
                          const SliverToBoxAdapter(child: SizedBox(height: 16)),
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
    ),
  );
}

typedef ReaderFontLabelRenderer =
    Future<Uint8List?> Function(ReaderFont font, String text, TextStyle style);

/// Uses the reader browser for installed fonts Flutter cannot load.
class ForkReaderFontLabel extends StatefulWidget {
  const ForkReaderFontLabel({
    super.key,
    required this.font,
    required this.text,
    required this.style,
    required this.render,
  });

  final ReaderFont font;
  final String text;
  final TextStyle style;
  final ReaderFontLabelRenderer render;

  @override
  State<ForkReaderFontLabel> createState() => _ForkReaderFontLabelState();
}

class _ForkReaderFontLabelState extends State<ForkReaderFontLabel> {
  Future<Uint8List?>? _image;

  @override
  void initState() {
    super.initState();
    _updateImage();
  }

  @override
  void didUpdateWidget(ForkReaderFontLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.font.id != widget.font.id ||
        oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        ReaderFontService().needsWebPreview(widget.font) != (_image != null)) {
      _updateImage();
    }
  }

  void _updateImage() {
    _image = ReaderFontService().needsWebPreview(widget.font)
        ? widget.render(widget.font, widget.text, widget.style)
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Text(
      widget.text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: widget.style,
    );
    final image = _image;
    if (image == null) return fallback;
    final size = MediaQuery.textScalerOf(
      context,
    ).scale(widget.style.fontSize ?? 16);
    return FutureBuilder(
      future: image,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (snapshot.connectionState != ConnectionState.done || bytes == null) {
          return fallback;
        }
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: Image.memory(
            bytes,
            height: size * 1.6,
            fit: BoxFit.fitHeight,
            alignment: AlignmentDirectional.centerStart,
            semanticLabel: widget.text,
          ),
        );
      },
    );
  }
}
