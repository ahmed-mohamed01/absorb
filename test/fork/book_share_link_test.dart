import 'package:absorb/services/fork/book_share_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('bookShareUrl', () {
    test('plain server root', () {
      expect(bookShareUrl('https://books.example.net', '482').toString(), 'https://books.example.net/book/482');
    });

    test('trailing slash and sub-path are kept once', () {
      expect(bookShareUrl('https://example.net/orbit/', '7').toString(), 'https://example.net/orbit/book/7');
    });

    test('credentials, query and fragment are dropped', () {
      expect(bookShareUrl('https://me:secret@example.net:8443/?x=1#y', '9').toString(), 'https://example.net:8443/book/9');
    });
  });

  test('bookShareText puts the link on its own line', () {
    final url = Uri.parse('https://e.net/book/1');
    expect(bookShareText('Dune', 'Frank Herbert', url), 'Dune by Frank Herbert\nhttps://e.net/book/1');
    expect(bookShareText('Dune', '', url), 'Dune\nhttps://e.net/book/1');
    expect(bookShareText('Dune', null, url), 'Dune\nhttps://e.net/book/1');
  });

  group('parseBookShareLink', () {
    test('finds the link inside a message', () {
      final r = parseBookShareLink('Project Hail Mary by Andy Weir\nhttps://books.example.net/book/482 enjoy');
      expect(r!.bookId, '482');
      expect(r.server.toString(), 'https://books.example.net');
    });

    test('keeps a sub-path as part of the server', () {
      final r = parseBookShareLink('https://example.net/orbit/book/7');
      expect(r!.server.toString(), 'https://example.net/orbit');
      expect(r.bookId, '7');
    });

    test('first book link wins over other URLs', () {
      final r = parseBookShareLink('see https://other.org/page then https://e.net/book/3 and https://e.net/book/4');
      expect(r!.bookId, '3');
    });

    test('trailing slash and punctuation are tolerated', () {
      expect(parseBookShareLink('(https://e.net/book/12/).')!.bookId, '12');
    });

    test('not a book link', () {
      expect(parseBookShareLink('https://e.net/books/12'), isNull);
      expect(parseBookShareLink('https://e.net/book/abc'), isNull);
      expect(parseBookShareLink('no link here'), isNull);
      expect(parseBookShareLink('ftp://e.net/book/1'), isNull);
    });
  });

  group('sameServer', () {
    test('host case and default port do not matter', () {
      expect(sameServer(Uri(scheme: 'https', host: 'Books.Example.NET', port: 443, path: '/'), Uri.parse('https://books.example.net')), isTrue);
    });

    test('different host, port or sub-path is another server', () {
      final a = Uri.parse('https://books.example.net');
      expect(sameServer(a, Uri.parse('https://other.net')), isFalse);
      expect(sameServer(a, Uri.parse('https://books.example.net:8443')), isFalse);
      expect(sameServer(Uri.parse('https://e.net/a'), Uri.parse('https://e.net/b')), isFalse);
    });

    test('http and https of the same host match', () {
      expect(sameServer(Uri.parse('http://e.net'), Uri.parse('https://e.net')), isTrue);
    });
  });

  test('sharedTextFromAppLink reads the forwarded text', () {
    final link = Uri.parse('lectern://book?link=${Uri.encodeComponent('Dune https://e.net/book/1')}');
    expect(sharedTextFromAppLink(link), 'Dune https://e.net/book/1');
    expect(sharedTextFromAppLink(Uri.parse('lectern://setup?x=1')), isNull);
    expect(sharedTextFromAppLink(Uri.parse('lectern://book')), isNull);
  });

  group('parseBookShareLink wrappers', () {
    test('single quotes and closing marks around the link', () {
      expect(parseBookShareLink("look 'https://e.net/book/12' ok")!.bookId, '12');
      expect(parseBookShareLink('«https://e.net/book/12»')!.bookId, '12');
      expect(parseBookShareLink('“https://e.net/book/12”。')!.bookId, '12');
      expect(parseBookShareLink('https://e.net/book/12?ref=x#top')!.bookId, '12');
    });
  });

  group('onServer', () {
    final link = Uri.parse('https://books.example.net');
    test('matches the main or the local address', () {
      expect(onServer(link, ['http://192.168.1.10:6060', 'https://books.example.net/']), isTrue);
      expect(onServer(Uri.parse('http://192.168.1.10:6060'), ['https://books.example.net', 'http://192.168.1.10:6060']), isTrue);
    });
    test('ignores missing and empty addresses', () {
      expect(onServer(link, [null, '', 'https://other.net']), isFalse);
    });
  });

  group('shareFileName', () {
    test('keeps letters of any script', () {
      expect(shareFileName('Мастер и Маргарита', '.epub'), 'Мастер и Маргарита.epub');
      expect(shareFileName('الطريق', '.pdf'), 'الطريق.pdf');
    });
    test('drops path and odd characters', () {
      expect(shareFileName('a/../b: c?', '.epub'), 'ab c.epub');
      expect(shareFileName('???', '.epub'), 'book.epub');
    });
    test('falls back to .epub for a bad extension', () {
      expect(shareFileName('Dune', './a'), 'Dune.epub');
      expect(shareFileName('Dune', ''), 'Dune.epub');
      expect(shareFileName('Dune', '.AZW3'), 'Dune.azw3');
    });
  });

  test('shareFileDetail', () {
    expect(shareFileDetail('.epub', 1258291), 'EPUB, 1.2 MB');
    expect(shareFileDetail('.pdf', null), 'PDF');
    expect(shareFileDetail('', 0), isNull);
  });

  group('isFreshAppLink', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1000000000);
    Uri at(int ms) => Uri.parse('lectern://book?link=x&t=$ms');
    test('a link handed over moments ago is fresh', () {
      expect(isFreshAppLink(at(1000000000 - 5000), now), isTrue);
    });
    test('a link replayed long after is not', () {
      expect(isFreshAppLink(at(1000000000 - 3 * 60 * 1000), now), isFalse);
    });
    test('a link with no or a bad time is not', () {
      expect(isFreshAppLink(Uri.parse('lectern://book?link=x'), now), isFalse);
      expect(isFreshAppLink(Uri.parse('lectern://book?link=x&t=soon'), now), isFalse);
    });
  });

  group('ShareLinkQueue', () {
    test('opens at once when the account is loaded', () {
      final q = ShareLinkQueue();
      expect(q.offer('a', loading: false), 'a');
      expect(q.waiting, isFalse);
    });

    test('waits while loading, then gives out only the newest once', () {
      final q = ShareLinkQueue();
      expect(q.offer('a', loading: true), isNull);
      expect(q.offer('b', loading: true), isNull);
      expect(q.waiting, isTrue);
      expect(q.take(loading: true), isNull);
      expect(q.take(loading: false), 'b');
      expect(q.take(loading: false), isNull);
      expect(q.waiting, isFalse);
    });
  });
}
