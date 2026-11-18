// Fork copy of upstream `lib/services/reader_font_service.dart`, changed for the fork. Upstream changes to
// that file are listed by scripts/fork/drift.py; port them here.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api_service.dart';
import '../scoped_prefs.dart';

/// Where a reader font comes from.
enum ReaderFontSource { builtin, online, server, mine }

/// One file of a downloadable font: a weight and style, or a variable font's
/// whole weight range.
class ReaderFontFace {
  /// Public URL (online fonts); empty for BookOrbit faces.
  final String url;

  /// BookOrbit scope ('server' or 'user') and file id; empty/0 otherwise.
  final String scope;
  final int serverId;

  /// ttf, otf, woff or woff2.
  final String format;
  final int weight;
  final String style;
  final int? weightMin;
  final int? weightMax;

  /// File name without extension in the fonts folder.
  final String fileKey;

  const ReaderFontFace({
    required this.fileKey,
    this.url = '',
    this.scope = '',
    this.serverId = 0,
    this.format = 'ttf',
    this.weight = 400,
    this.style = 'normal',
    this.weightMin,
    this.weightMax,
  });

  String get fileName => '$fileKey.$format';

  String get _mime => switch (format) {
    'woff2' => 'font/woff2',
    'woff' => 'font/woff',
    'otf' => 'font/otf',
    _ => 'font/ttf',
  };

  String get _cssFormat => switch (format) {
    'woff2' => 'woff2',
    'woff' => 'woff',
    'otf' => 'opentype',
    _ => 'truetype',
  };
}

/// A reader font. Built-ins use device fonts via a CSS family stack;
/// downloadable ones are fetched once and render in the book through an
/// injected @font-face, and in the picker's previews through [previewFamily].
class ReaderFont {
  final String id;
  final String label;

  /// CSS font-family value. For built-ins this is a generic stack; for
  /// downloadables it's the family name the injected @font-face declares.
  final String family;
  final ReaderFontSource source;
  final List<ReaderFontFace> faces;

  /// Flutter family for a built-in's preview (null = the app's own font).
  final String? builtinPreviewFamily;

  const ReaderFont({
    required this.id,
    required this.label,
    required this.family,
    this.source = ReaderFontSource.builtin,
    this.faces = const [],
    this.builtinPreviewFamily,
  });

  bool get downloadable => faces.isNotEmpty;

  /// The Flutter family the picker draws this font's "Aa" in.
  String? get previewFamily => downloadable ? 'absorb-reader-font-${_fnv(id)}' : builtinPreviewFamily;
}

String _fnv(String s) {
  var h = 0x811c9dc5;
  for (final c in utf8.encode(s)) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16);
}

const kBuiltinReaderFonts = [
  ReaderFont(id: 'original', label: 'Original', family: ''),
  ReaderFont(id: 'serif', label: 'Serif', family: 'Georgia, "Times New Roman", serif', builtinPreviewFamily: 'serif'),
  ReaderFont(
    id: 'sans',
    label: 'Sans',
    family: 'system-ui, Roboto, "Helvetica Neue", Arial, sans-serif',
    builtinPreviewFamily: 'sans-serif',
  ),
];

// Versioned TrueType and OpenType fonts work in both the EPUB and preview.
ReaderFont _online(String id, String label, String url, {String? family, String format = 'ttf'}) => ReaderFont(
  id: id,
  label: label,
  family: family ?? label,
  source: ReaderFontSource.online,
  faces: [ReaderFontFace(fileKey: id, url: url, format: format)],
);

final kDownloadableReaderFonts = [
  _online('lora', 'Lora', 'https://fonts.gstatic.com/s/lora/v37/0QI6MX1D_JOuGQbT0gvTJPa787weuxJBkqg.ttf'),
  _online('merriweather', 'Merriweather', 'https://fonts.gstatic.com/s/merriweather/v33/u-4D0qyriQwlOrhSvowK_l5UcA6zuSYEqOzpPe3HOZJ5eX1WtLaQwmYiScCmDxhtNOKl8yDr3icaFF3w.ttf'),
  _online('literata', 'Literata', 'https://fonts.gstatic.com/s/literata/v40/or3PQ6P12-iJxAIgLa78DkrbXsDgk0oVDaDPYLanFLHpPf2TbBG_J_HWSQ.ttf'),
  _online('eb-garamond', 'EB Garamond', 'https://fonts.gstatic.com/s/ebgaramond/v33/SlGDmQSNjdsmc35JDF1K5E55YMjF_7DPuGi-6_RkBI96.ttf'),
  _online('bitter', 'Bitter', 'https://fonts.gstatic.com/s/bitter/v42/raxhHiqOu8IVPmnRc6SY1KXhnF_Y8fbfOLjOWA.ttf'),
  _online('pt-serif', 'PT Serif', 'https://fonts.gstatic.com/s/ptserif/v19/EJRVQgYoZZY2vCFuvAFWzro.ttf'),
  _online('source-sans-3', 'Source Sans', 'https://fonts.gstatic.com/s/sourcesans3/v20/nwpBtKy2OAdR1K-IwhWudF-R9QMylBJAV3Bo8Ky462EK9C4.ttf', family: 'Source Sans 3'),
  _online('inter', 'Inter', 'https://fonts.gstatic.com/s/inter/v20/UcCO3FwrK3iLTeHuS_nVMrMxCp50SjIw2boKoduKmMEVuLyfAZ9hjQ.ttf'),
  _online('atkinson-hyperlegible', 'Atkinson Hyperlegible', 'https://fonts.gstatic.com/s/atkinsonhyperlegible/v12/9Bt23C1KxNDXMspQ1lPyU89-1h6ONRlW45G04pIt.ttf'),
  _online('opendyslexic', 'OpenDyslexic', 'https://raw.githubusercontent.com/antijingoist/opendyslexic/77bda89f3f2069c78d81d33de43b461c2de6c48e/compiled/OpenDyslexic-Regular.otf', format: 'otf'),
];

/// [value] as a CSS string. Quotes, backslashes, angle brackets and control
/// characters become hex escapes, so a server-set family name can neither
/// end the string nor close a style element.
String cssString(String value) {
  final out = StringBuffer('"');
  for (final c in value.runes) {
    if (c == 0x22 || c == 0x5c || c == 0x3c || c == 0x3e || c < 0x20 || c == 0x7f) {
      out.write('\\${c.toRadixString(16)} ');
    } else {
      out.writeCharCode(c);
    }
  }
  out.write('"');
  return out.toString();
}

/// [font]'s CSS font-family value: a built-in's stack as is (app constants),
/// a downloaded family as one quoted name, or [empty] for the book's own
/// font. Unquoted, a name like "Source Sans 3" is invalid and falls back.
String readerFontCssFamily(ReaderFont font, {String empty = ''}) {
  if (font.family.isEmpty) return empty;
  return font.downloadable ? cssString(font.family) : font.family;
}

ReaderFont? readerFontById(String id) {
  for (final f in kBuiltinReaderFonts) {
    if (f.id == id) return f;
  }
  for (final f in kDownloadableReaderFonts) {
    if (f.id == id) return f;
  }
  for (final f in ReaderFontService()._serverFonts) {
    if (f.id == id) return f;
  }
  return null;
}

/// Downloads and caches reader fonts, and keeps the account's BookOrbit font
/// list. Singleton + ChangeNotifier so the picker reflects download/installed
/// state live. Install state is stored globally (raw prefs, not per-account)
/// since font files are shared across profiles; the BookOrbit list is per
/// account.
class ReaderFontService extends ChangeNotifier {
  static final ReaderFontService _instance = ReaderFontService._();
  factory ReaderFontService() => _instance;
  ReaderFontService._();

  static const _kInstalled = 'reader_fonts_installed';
  static const _kCatalog = 'reader_fonts_bookorbit';

  final Set<String> _installed = {};
  final Map<String, Future<bool>> _downloading = {};
  final Set<String> _registered = {};
  List<ReaderFont> _serverFonts = const [];
  String _catalogRaw = '\u0000';
  bool _loaded = false;
  Future<void>? _loading;
  bool _refreshing = false;
  bool _refreshFailed = false;

  /// The BookOrbit fonts of the signed-in account, as last read.
  List<ReaderFont> get bookOrbitFonts => _serverFonts;
  bool get refreshing => _refreshing;
  bool get refreshFailed => _refreshFailed;

  /// Every downloadable font the picker knows of.
  Iterable<ReaderFont> get allDownloadable sync* {
    yield* _serverFonts;
    yield* kDownloadableReaderFonts;
  }

  /// Fonts on this device, in the order the picker shows them.
  List<ReaderFont> get installedFonts => [
    for (final f in allDownloadable)
      if (_installed.contains(f.id)) f,
  ];

  Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/reader_fonts');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Reads install state and the account's font list, and registers every
  /// installed font for previews. Safe to call often: it only rereads the
  /// list when the account changed.
  Future<void> load() {
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final d = await _dir();
    var changed = false;
    if (!_loaded) {
      _installed.addAll(prefs.getStringList(_kInstalled) ?? const []);
      _loaded = true;
      changed = true;
    }
    final raw = await ScopedPrefs.getString(_kCatalog);
    if (raw != _catalogRaw) {
      _catalogRaw = raw ?? '';
      _serverFonts = _parseCatalog(raw);
      changed = true;
    }
    // Drop entries whose files went missing (e.g. cache cleared), and move
    // fonts fetched as woff2 by older versions onto TrueType.
    final legacy = <ReaderFont>[];
    for (final id in _installed.toList()) {
      final f = readerFontById(id);
      if (f == null) continue; // another account's font: leave it be
      final missing = f.faces.any((x) => !File('${d.path}/${x.fileName}').existsSync());
      if (!missing) continue;
      if (f.source == ReaderFontSource.online && await _moveLegacyNativeFont(f, d)) {
        changed = true;
        continue;
      }
      if (f.source == ReaderFontSource.online &&
          (File('${d.path}/${f.id}.woff2').existsSync() ||
           File('${d.path}/${f.id}.font').existsSync())) {
        legacy.add(f);
        continue;
      }
      _installed.remove(id);
      changed = true;
    }
    if (changed) await _persist();
    await Future.wait([for (final f in installedFonts) _register(f, d)]);
    if (changed) notifyListeners();
    for (final f in legacy) {
      // Wait for the current catalog load before joining the download.
      unawaited(download(f, upgrade: true));
    }
  }

  Future<bool> _moveLegacyNativeFont(ReaderFont font, Directory directory) async {
    final native = File('${directory.path}/${font.id}.font');
    if (!await native.exists()) return false;
    try {
      await native.rename('${directory.path}/${font.faces.single.fileName}');
      return true;
    } on FileSystemException {
      // The cache can be rebuilt from the verified catalogue.
      return false;
    }
  }

  bool needsWebPreview(ReaderFont font) =>
      font.downloadable &&
      isInstalled(font.id) &&
      !_registered.contains(font.previewFamily);

  bool isInstalled(String id) => _installed.contains(id);
  bool isDownloading(String id) => _downloading.containsKey(id);

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kInstalled, _installed.toList());
  }

  /// Loads the font's files into Flutter so its preview draws in it.
  Future<void> _register(ReaderFont f, Directory d) async {
    final family = f.previewFamily;
    if (family == null || _registered.contains(family)) return;
    final files = [
      for (final x in f.faces)
        if (File('${d.path}/${x.fileName}').existsSync() && x.format != 'woff2' && x.format != 'woff')
          File('${d.path}/${x.fileName}'),
    ];
    if (files.isEmpty) return;
    try {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(file.readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await loader.load();
      _registered.add(family);
    } catch (e) {
      debugPrint('[ReaderFont] preview not loaded for ${f.id}: $e');
    }
  }

  /// Rereads the account's fonts from BookOrbit. A no-op for other servers.
  Future<void> refreshCatalog(ApiService? api) async {
    await load();
    if (api is! BookOrbitApiService || _refreshing) return;
    _refreshing = true;
    _refreshFailed = false;
    notifyListeners();
    try {
      final faces = await api.forkFontFaces();
      final raw = jsonEncode({'origin': api.forkFontOrigin, 'faces': faces});
      await ScopedPrefs.setString(_kCatalog, raw);
      _catalogRaw = raw;
      _serverFonts = _parseCatalog(raw);
      _api = api;
    } catch (e) {
      _refreshFailed = true;
      debugPrint('[ReaderFont] BookOrbit fonts not read: $e');
    } finally {
      _refreshing = false;
      notifyListeners();
    }
  }

  BookOrbitApiService? _api;

  /// The API BookOrbit font files are fetched through.
  set api(ApiService? api) {
    _api = api is BookOrbitApiService ? api : null;
  }

  static List<ReaderFont> _parseCatalog(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final origin = _fnv('${m['origin'] ?? ''}');
      final byFamily = <String, List<ReaderFontFace>>{};
      final labels = <String, String>{};
      for (final e in (m['faces'] as List? ?? const []).whereType<Map>()) {
        final scope = e['scope'] == 'server' ? 'server' : 'user';
        final id = (e['id'] as num?)?.toInt();
        final name = '${e['familyName'] ?? ''}'.trim();
        final format = '${e['format'] ?? ''}'.toLowerCase();
        if (id == null || name.isEmpty || !const {'ttf', 'otf', 'woff', 'woff2'}.contains(format)) continue;
        final key = 'bo:$scope:$origin:$name';
        labels[key] = name;
        (byFamily[key] ??= []).add(
          ReaderFontFace(
            fileKey: 'bo-$origin-$scope-$id',
            scope: scope,
            serverId: id,
            format: format,
            weight: (e['weight'] as num?)?.toInt() ?? 400,
            style: e['style'] == 'italic' ? 'italic' : 'normal',
            weightMin: (e['weightMin'] as num?)?.toInt(),
            weightMax: (e['weightMax'] as num?)?.toInt(),
          ),
        );
      }
      final fonts = [
        for (final e in byFamily.entries)
          ReaderFont(
            id: e.key,
            label: labels[e.key]!,
            // The name the injected @font-face declares; quotes and
            // backslashes would end the CSS string early.
            family: labels[e.key]!.replaceAll(RegExp(r'["\\]'), ''),
            source: e.key.startsWith('bo:server:') ? ReaderFontSource.server : ReaderFontSource.mine,
            faces: e.value,
          ),
      ];
      fonts.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
      return fonts;
    } catch (e) {
      debugPrint('[ReaderFont] font list unreadable: $e');
      return const [];
    }
  }

  Future<Uint8List?> _bytes(ReaderFontFace x) async {
    if (x.url.isNotEmpty) {
      final resp = await http.get(Uri.parse(x.url)).timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
        throw Exception('HTTP ${resp.statusCode}');
      }
      return resp.bodyBytes;
    }
    final api = _api;
    if (api == null) throw Exception('not signed in to BookOrbit');
    return api.forkFontFile(x.scope, x.serverId);
  }

  /// Fetches every face; true when all of them landed.
  Future<bool> _fetch(ReaderFont font) async {
    final d = await _dir();
    for (final x in font.faces) {
      final file = File('${d.path}/${x.fileName}');
      if (await file.exists()) continue;
      final bytes = await _bytes(x);
      if (bytes == null || bytes.isEmpty) throw Exception('no file for ${x.fileKey}');
      final pending = File('${file.path}.part');
      await pending.writeAsBytes(bytes);
      await pending.rename(file.path);
    }
    return true;
  }

  Future<bool> download(ReaderFont font, {bool upgrade = false}) async {
    if (!font.downloadable) return true;
    try {
      // Legacy upgrades are scheduled by load() and must not trigger it again.
      if (!upgrade) await load();
    } catch (error) {
      debugPrint('[ReaderFont] cache load failed: $error');
      return false;
    }
    final pending = _downloading[font.id];
    if (pending != null) return pending;
    if (_installed.contains(font.id) && !upgrade) return true;
    final request = Future<bool>.microtask(() => _install(font));
    _downloading[font.id] = request;
    notifyListeners();
    return request;
  }

  Future<bool> _install(ReaderFont font) async {
    try {
      await _fetch(font);
      _css.drop(font.id);
      _installed.add(font.id);
      await _persist();
      final directory = await _dir();
      await _register(font, directory);
      if (font.source == ReaderFontSource.online) {
        final legacy = File('${directory.path}/${font.id}.woff2');
        if (await legacy.exists()) await legacy.delete();
      }
      return true;
    } catch (e) {
      debugPrint('[ReaderFont] download failed ${font.id}: $e');
      return false;
    } finally {
      _downloading.remove(font.id);
      notifyListeners();
    }
  }

  Future<void> remove(String id) async {
    await load();
    final d = await _dir();
    final font = readerFontById(id);
    for (final x in font?.faces ?? const <ReaderFontFace>[]) {
      final f = File('${d.path}/${x.fileName}');
      if (await f.exists()) await f.delete();
    }
    final legacy = File('${d.path}/$id.woff2');
    if (await legacy.exists()) await legacy.delete();
    _installed.remove(id);
    _css.drop(id);
    await _persist();
    notifyListeners();
  }

  /// Built rules by font id. A family's files run to megabytes as base64 and
  /// the reader asks on every mount, settings close and picker row.
  final _css = FontFaceCssCache();

  /// Notifications also fire for download progress and catalogue rereads
  /// that change nothing, so only fonts no longer on this device are dropped.
  @override
  void notifyListeners() {
    _css.retainOnly({for (final f in installedFonts) f.id});
    super.notifyListeners();
  }

  /// The @font-face rules for [font] as data URIs, or '' when it isn't on
  /// this device.
  Future<String> fontFaceCss(ReaderFont font) => _css.get(
    font.id,
    fontFaceCssSignature(font, installed: _installed.contains(font.id)),
    () => _buildFontFaceCss(font),
  );

  Future<String> _buildFontFaceCss(ReaderFont font) async {
    await load();
    if (!font.downloadable || !_installed.contains(font.id)) return '';
    final d = await _dir();
    final rules = StringBuffer();
    for (final x in font.faces) {
      var file = File('${d.path}/${x.fileName}');
      var face = x;
      if (!await file.exists()) {
        // Fetched by an older version, before the move to TrueType.
        file = File('${d.path}/${font.id}.woff2');
        if (font.source != ReaderFontSource.online || !await file.exists()) continue;
        face = ReaderFontFace(fileKey: font.id, format: 'woff2');
      }
      // Read and encoded off the UI thread.
      final path = file.path;
      final b64 = await Isolate.run(() => base64Encode(File(path).readAsBytesSync()));
      final weight = face.weightMin != null && face.weightMax != null
          ? '${face.weightMin} ${face.weightMax}'
          : '${face.weight}';
      rules.write(
        '@font-face{font-family:${cssString(font.family)};'
        'src:url(data:${face._mime};base64,$b64) format("${face._cssFormat}");'
        'font-weight:$weight;font-style:${face.style};font-display:swap;}',
      );
    }
    return rules.toString();
  }
}

/// What a font's built rules depend on: its family name, whether it is on
/// this device, and its files. A change to any of them rebuilds the rules.
String fontFaceCssSignature(ReaderFont font, {required bool installed}) => [
  font.family,
  installed,
  for (final x in font.faces) '${x.fileName}:${x.weight}:${x.weightMin}:${x.weightMax}:${x.style}',
].join('|');

/// Built @font-face rules, one entry per font id, kept until the font's
/// signature changes or the font leaves the device.
class FontFaceCssCache {
  final Map<String, ({String signature, Future<String> css})> _byId = {};

  int get length => _byId.length;

  /// The rules for [id] built for [signature], building them once with
  /// [build]. A failed build is asked again next time.
  Future<String> get(String id, String signature, Future<String> Function() build) {
    final hit = _byId[id];
    if (hit != null && hit.signature == signature) return hit.css;
    final css = build();
    final entry = (signature: signature, css: css);
    _byId[id] = entry;
    css.then<void>((_) {}, onError: (Object _) {
      if (identical(_byId[id], entry)) _byId.remove(id);
    });
    return css;
  }

  void drop(String id) => _byId.remove(id);

  /// Drops the rules of every font not in [ids].
  void retainOnly(Set<String> ids) => _byId.removeWhere((id, _) => !ids.contains(id));
}
