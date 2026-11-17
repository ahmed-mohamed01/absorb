import 'package:absorb/services/fork/reader_font_service.dart';
import 'package:flutter_test/flutter_test.dart';

ReaderFont _font(String family, {String file = 'f'}) => ReaderFont(
  id: 'bo:server:1:$family',
  label: family,
  family: family,
  source: ReaderFontSource.server,
  faces: [ReaderFontFace(fileKey: file)],
);

void main() {
  group('cssString', () {
    test('quotes a family with a number token', () {
      expect(cssString('Source Sans 3'), '"Source Sans 3"');
    });

    test('a hostile name cannot leave the string', () {
      final css = cssString('X";background:url(https://h/x)</style>\\');
      expect(css, '"X\\22 ;background:url(https://h/x)\\3c /style\\3e \\5c "');
      // One string: the only unescaped quotes are the outer two.
      expect(RegExp(r'(?<!\\)"').allMatches(css).length, 2);
    });

    test('escapes control characters', () {
      expect(cssString('a\nb'), '"a\\a b"');
    });
  });

  group('readerFontCssFamily', () {
    test('quotes downloaded families', () {
      expect(readerFontCssFamily(_font('Source Sans 3')), '"Source Sans 3"');
    });

    test('keeps built-in stacks as they are', () {
      final serif = kBuiltinReaderFonts.firstWhere((f) => f.id == 'serif');
      expect(readerFontCssFamily(serif), serif.family);
    });

    test('the book font gives the fallback', () {
      expect(
        readerFontCssFamily(kBuiltinReaderFonts.first, empty: 'inherit'),
        'inherit',
      );
    });
  });

  group('FontFaceCssCache', () {
    test('builds once while the signature holds', () async {
      final cache = FontFaceCssCache();
      var builds = 0;
      Future<String> build() async => 'css${++builds}';
      final sig = fontFaceCssSignature(_font('A'), installed: true);
      expect(await cache.get('a', sig, build), 'css1');
      expect(await cache.get('a', sig, build), 'css1');
      expect(builds, 1);
    });

    test('rebuilds when install state or files change', () async {
      final cache = FontFaceCssCache();
      var builds = 0;
      Future<String> build() async => 'css${++builds}';
      final font = _font('A');
      await cache.get('a', fontFaceCssSignature(font, installed: false), build);
      await cache.get('a', fontFaceCssSignature(font, installed: true), build);
      await cache.get(
        'a',
        fontFaceCssSignature(_font('A', file: 'g'), installed: true),
        build,
      );
      expect(builds, 3);
      expect(cache.length, 1);
    });

    test(
      'retainOnly keeps fonts still on the device and drops the rest',
      () async {
        final cache = FontFaceCssCache();
        Future<String> build() async => 'css';
        await cache.get('a', 's', build);
        await cache.get('b', 's', build);
        cache.retainOnly({'a'});
        expect(cache.length, 1);
        var builds = 0;
        await cache.get('a', 's', () async => 'x${++builds}');
        expect(builds, 0);
      },
    );

    test('a failed build is tried again', () async {
      final cache = FontFaceCssCache();
      await expectLater(
        cache.get('a', 's', () async => throw Exception('io')),
        throwsException,
      );
      await Future<void>.delayed(Duration.zero);
      expect(await cache.get('a', 's', () async => 'ok'), 'ok');
    });
  });
}
