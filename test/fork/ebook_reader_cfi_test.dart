import 'package:absorb/widgets/fork/ebook_reader_cfi.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('orders CFIs by book position', () {
    expect(compareCfi('epubcfi(/6/4!/4/2/1:0)', 'epubcfi(/6/6!/4/2/1:0)'), -1);
    expect(compareCfi('epubcfi(/6/4!/4/10/1:0)', 'epubcfi(/6/4!/4/2/1:0)'), 1);
    expect(compareCfi('epubcfi(/6/4!/4/2/1:9)', 'epubcfi(/6/4!/4/2/1:30)'), -1);
    expect(compareCfi('epubcfi(/6/4!/4/2)', 'epubcfi(/6/4!/4/2/1:0)'), -1);
    expect(
      compareCfi('epubcfi(/6/4[ch1]!/4/2[p]/1:5)', 'epubcfi(/6/4!/4/2/1:5)'),
      0,
    );
  });

  test('reads a range CFI as its start', () {
    expect(
      compareCfi('epubcfi(/6/4!/4/2,/1:5,/1:20)', 'epubcfi(/6/4!/4/2/1:5)'),
      0,
    );
  });

  test('finds a point on a page, and gives up on unreadable CFIs', () {
    const start = 'epubcfi(/6/4!/4/2/1:0)';
    const end = 'epubcfi(/6/4!/4/8/1:12)';
    expect(cfiOnPage('epubcfi(/6/4!/4/4/1:3)', start, end), isTrue);
    expect(cfiOnPage(start, start, end), isTrue);
    expect(cfiOnPage('epubcfi(/6/4!/4/8/1:13)', start, end), isFalse);
    expect(cfiOnPage('epubcfi(/6/2!/4/2/1:0)', start, end), isFalse);
    expect(cfiOnPage('garbage', start, end), isFalse);
    expect(compareCfi('garbage', start), isNull);
  });
}
