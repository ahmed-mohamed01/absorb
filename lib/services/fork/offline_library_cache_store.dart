import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'offline_library_cache_model.dart';

// Fork-owned, no Flutter: the files behind Cache Library for offline viewing.
// They sit in the account's snapshot folder (`library_snapshot/<sha1 of the
// scope>/details/`), so pruning a removed account takes them with it:
//   index.json   per book: list updatedAt, cover version, bytes, own covers
//   <id>.json    the book's detail as `getLibraryItem` maps it
// Every write goes through a temp file and a rename. A detail is read only
// when its sheet opens; nothing here keeps details in memory. See
// FORK_NOTES.md.

class ForkOfflineDetailStore {
  ForkOfflineDetailStore(this.dir);

  /// `details/` inside an account's snapshot folder.
  final Directory dir;

  static ForkOfflineDetailStore inScopeFolder(Directory scopeFolder) =>
      ForkOfflineDetailStore(Directory('${scopeFolder.path}/details'));

  /// Text over this many bytes is decoded and encoded on another isolate.
  static const int inlineLimit = 100 * 1024;

  File get _index => File('${dir.path}/index.json');

  File? _detail(String id) =>
      forkSafeCacheId(id) ? File('${dir.path}/$id.json') : null;

  static int _tmpSeq = 0;

  Future<void> _writeAtomically(File file, List<int> bytes) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.${pid}_${_tmpSeq++}.tmp');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      rethrow;
    }
  }

  /// The index, or an empty one when there is none or it can't be read.
  Future<ForkCacheIndex> readIndex() async {
    try {
      if (!await _index.exists()) return ForkCacheIndex();
      final text = await _index.readAsString();
      final raw = text.length > inlineLimit
          ? await Isolate.run(() => jsonDecode(text))
          : jsonDecode(text);
      return ForkCacheIndex.fromJson(raw) ?? ForkCacheIndex();
    } catch (_) {
      return ForkCacheIndex();
    }
  }

  Future<void> writeIndex(ForkCacheIndex index) async {
    final json = index.toJson();
    final bytes = index.items.length > 500
        ? await Isolate.run(() => utf8.encode(jsonEncode(json)))
        : utf8.encode(jsonEncode(json));
    await _writeAtomically(_index, bytes);
  }

  /// Saves one book's detail; answers the bytes written. Throws for an id
  /// that can't name a file.
  Future<int> writeDetail(String id, Map<String, dynamic> item) async {
    final file = _detail(id);
    if (file == null) throw ArgumentError.value(id, 'id', 'not a safe id');
    // Most details are a few KB: encoded here. A book with a long chapter
    // list or description goes to another isolate, told by a count that
    // stops at the limit, so it is encoded once and never on this thread.
    final bytes = forkJsonLooksBig(item, inlineLimit)
        ? await Isolate.run(() => utf8.encode(jsonEncode(item)))
        : utf8.encode(jsonEncode(item));
    await _writeAtomically(file, bytes);
    return bytes.length;
  }

  /// One book's saved detail, or null (none, unreadable, unsafe id).
  Future<Map<String, dynamic>?> readDetail(String id) async {
    final file = _detail(id);
    if (file == null) return null;
    try {
      if (!await file.exists()) return null;
      final text = await file.readAsString();
      final raw = text.length > inlineLimit
          ? await Isolate.run(() => jsonDecode(text))
          : jsonDecode(text);
      return raw is Map<String, dynamic> && raw['id'] == id ? raw : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasDetail(String id) async {
    final file = _detail(id);
    return file != null && await file.exists();
  }

  Future<void> deleteDetail(String id) async {
    final file = _detail(id);
    if (file == null) return;
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Deletes everything saved here and answers the cover keys the feature
  /// downloaded, for the caller to take out of the cover cache. The index
  /// goes first: a removal killed half way leaves details no index lists,
  /// never an index listing books whose details are gone.
  Future<List<String>> deleteAll() async {
    final index = await readIndex();
    final covers = [for (final e in index.items.values) ...e.covers];
    try {
      if (await _index.exists()) await _index.delete();
    } catch (_) {}
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
    return covers;
  }

  /// Temp files a kill left between a write and its rename (another
  /// process's: its pid is in the name).
  Future<void> sweepTemps() async {
    try {
      if (!await dir.exists()) return;
      await for (final e in dir.list()) {
        if (e is File &&
            e.path.endsWith('.tmp') &&
            !e.path.contains('.${pid}_')) {
          await e.delete();
        }
      }
    } catch (_) {}
  }
}
