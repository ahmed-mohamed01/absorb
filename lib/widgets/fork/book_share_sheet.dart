import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/api_service.dart';
import '../../services/ebook_cache.dart';
import '../../services/fork/book_share_link.dart';
import '../../utils/share_origin.dart';
import '../overlay_toast.dart';
import 'tinted_sheet.dart';

// Fork-owned: Share on a BookOrbit book's menu. A link to BookOrbit web's
// book page, and the ebook file if asked, through the phone's share sheet.
// See FORK_NOTES.md.

const _kShareTitle = 'Share this book';
const _kLinkLabel = 'Link';
const _kLinkHint = 'Opens the book for anyone on your server';
const _kFileLabel = 'Also send the file';
const _kShareAction = 'Share';
const _kPreparing = 'Getting the file';
const _kFileFailed = "Couldn't get the book file. Share the link, or try again.";

/// A stalled server gives up after this long without a byte.
const _kStall = Duration(seconds: 30);

/// Opens the share sheet for a BookOrbit book. [serverUrl] is the account's
/// main address (not the Local Server one, which only works at home).
/// [ebookFile] is the ebook entry to send (`ino`, `ebookFormat`,
/// `metadata.size`); null offers the link alone.
Future<void> showBookShareSheet(
  BuildContext context, {
  required ApiService api,
  required String serverUrl,
  required String itemId,
  required String title,
  String? author,
  Map<String, dynamic>? ebookFile,
  Color? tint,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _BookShareSheet(
      api: api,
      url: bookShareUrl(serverUrl, itemId),
      itemId: itemId,
      title: title,
      author: author,
      ebookFile: ebookFile,
      tint: tint,
    ),
  );
}

class _BookShareSheet extends StatefulWidget {
  final ApiService api;
  final Uri url;
  final String itemId;
  final String title;
  final String? author;
  final Map<String, dynamic>? ebookFile;
  final Color? tint;

  const _BookShareSheet({
    required this.api,
    required this.url,
    required this.itemId,
    required this.title,
    required this.author,
    required this.ebookFile,
    required this.tint,
  });

  @override
  State<_BookShareSheet> createState() => _BookShareSheetState();
}

class _BookShareSheetState extends State<_BookShareSheet> {
  bool _withFile = false;
  bool _busy = false;
  bool _closed = false;

  /// Share of the file fetched so far, 0 to 1; null while the size is unknown.
  double? _progress;

  late final String _ext = widget.ebookFile == null ? '' : ebookExtFromFile(widget.ebookFile!);
  late final String? _fileDetail = _detail();

  @override
  void dispose() {
    // Closing the sheet mid-download stops it at the next chunk or stall.
    _closed = true;
    super.dispose();
  }

  String? get _ino => widget.ebookFile?['ino'] as String?;

  /// A narrated EPUB is fetched without its audio (`buildReaderEbookUrl`),
  /// as the reader takes it, so its listed size would be wrong.
  bool get _narrated => _ino != null && widget.api.buildReaderEbookUrl(widget.itemId, _ino!) != widget.api.buildEbookUrl(widget.itemId, _ino!);

  String? _detail() {
    final size = (widget.ebookFile?['metadata'] as Map?)?['size'];
    return shareFileDetail(_ext, _narrated || size is! num ? null : size.toInt());
  }

  /// The ebook under its title in a folder of its own, emptied first so
  /// earlier shares don't pile up. The copy the reader keeps on the phone is
  /// used when it is current; otherwise the server's.
  Future<File?> _prepareFile() async {
    final ebook = widget.ebookFile, ino = _ino;
    if (ebook == null || ino == null) return null;
    final dir = Directory('${(await getTemporaryDirectory()).path}/fork_share');
    if (dir.existsSync()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final file = File('${dir.path}/${shareFileName(widget.title, _ext)}');

    final cached = await ebookCacheFileFor(widget.itemId, ebook);
    if (cached.existsSync() && cached.lengthSync() > 0 && await cachedEbookIsCurrent(cached, ebook)) {
      return cached.copy(file.path);
    }

    final request = http.Request('GET', Uri.parse(widget.api.buildReaderEbookUrl(widget.itemId, ino)));
    widget.api.mediaHeaders.forEach((k, v) => request.headers[k] = v);
    final response = await forkSharedHttpClient().send(request).timeout(_kStall);
    final type = response.headers['content-type'] ?? '';
    if (response.statusCode != 200 || type.contains('text/html')) {
      unawaited(response.stream.drain<void>().catchError((_) {}));
      return null;
    }
    final total = response.contentLength;
    final sink = file.openWrite();
    var got = 0, complete = false;
    try {
      // Leaving the loop cancels the response, so closing the sheet stops
      // the download without closing the shared client.
      await for (final chunk in response.stream.timeout(_kStall)) {
        if (_closed) return null;
        sink.add(chunk);
        got += chunk.length;
        if (total != null && total > 0 && mounted) setState(() => _progress = (got / total).clamp(0.0, 1.0));
      }
      complete = true;
    } finally {
      await sink.close();
      if (!complete && file.existsSync()) await file.delete();
    }
    return file;
  }

  /// Closes this sheet only, even when something has opened above it.
  void _close() {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).removeRoute(route);
    }
  }

  Future<void> _share() async {
    if (_busy) return;
    final text = bookShareText(widget.title, widget.author, widget.url);
    final origin = shareOriginFor(context);
    if (!_withFile) {
      _close();
      await Share.share(text, subject: widget.title, sharePositionOrigin: origin);
      return;
    }
    setState(() {
      _busy = true;
      _progress = null;
    });
    File? file;
    try {
      file = await _prepareFile();
    } catch (e) {
      debugPrint('[Share] file failed: ${e.runtimeType}');
    }
    if (!mounted) return;
    if (file == null) {
      setState(() => _busy = false);
      showOverlayToast(context, _kFileFailed, icon: Icons.error_outline_rounded);
      return;
    }
    _close();
    try {
      await Share.shareXFiles([XFile(file.path)], text: text, subject: widget.title, sharePositionOrigin: origin);
    } finally {
      // share_plus has made its own copy by now.
      if (file.existsSync()) await file.delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant);
    final fileDetail = _fileDetail;
    return Container(
      decoration: forkTintedSheetDecoration(context, widget.tint),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            forkSheetHandle(context),
            Text(_kShareTitle, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(widget.title, style: muted, maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link_rounded),
              title: const Text(_kLinkLabel),
              subtitle: Text('$_kLinkHint\n${widget.url.host}${widget.url.path}', style: muted),
              isThreeLine: true,
              trailing: Icon(Icons.check_rounded, color: cs.primary),
            ),
            if (widget.ebookFile != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.description_outlined),
                title: const Text(_kFileLabel),
                subtitle: fileDetail == null ? null : Text(fileDetail, style: muted),
                value: _withFile,
                onChanged: _busy ? null : (v) => setState(() => _withFile = v),
              ),
            const SizedBox(height: 12),
            // The bar keeps the button's height whether or not it shows, so
            // nothing shifts when a download starts.
            SizedBox(
              height: 4,
              child: _busy ? LinearProgressIndicator(value: _progress, borderRadius: BorderRadius.circular(2)) : null,
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : _share,
              icon: const Icon(Icons.share_rounded),
              label: Text(_busy ? _kPreparing : _kShareAction),
            ),
          ],
        ),
      ),
    );
  }
}
