import 'package:absorb/widgets/fork/book_menu_rows.dart';
import 'package:flutter_test/flutter_test.dart';

List<BookMenuRow> flat(BookMenuFacts f) => [for (final g in bookMenuRows(f)) ...g];

void main() {
  // A BookOrbit ebook on a phone with progress, on Continue Reading.
  const phoneBook = BookMenuFacts(
    noNowPlaying: true,
    bookOrbit: true,
    readableEbook: true,
    serverEbook: true,
    hasProgress: true,
    onContinueShelf: true,
    onContinueSeries: true,
    showInfo: true,
    hasItem: true,
    canUpdateMetadata: true,
    canDelete: true,
  );

  BookMenuFacts quick(BookMenuFacts f, {bool lacksPhonePlugins = false, bool web = false}) => BookMenuFacts(
        quick: true,
        noNowPlaying: f.noNowPlaying,
        web: web,
        lacksPhonePlugins: lacksPhonePlugins,
        bookOrbit: f.bookOrbit,
        readableEbook: f.readableEbook,
        serverEbook: f.serverEbook,
        hasProgress: f.hasProgress,
        onContinueShelf: f.onContinueShelf,
        onContinueSeries: f.onContinueSeries,
        hasItem: f.hasItem,
        canUpdateMetadata: f.canUpdateMetadata,
        canDelete: f.canDelete,
      );

  test('a phone gets no Now Playing row in either menu', () {
    expect(flat(phoneBook), isNot(contains(BookMenuRow.nowPlaying)));
    expect(flat(quick(phoneBook)), isNot(contains(BookMenuRow.nowPlaying)));
  });

  test('desktop keeps Now Playing', () {
    const desktop = BookMenuFacts(lacksPhonePlugins: true);
    expect(flat(desktop).first, BookMenuRow.nowPlaying);
  });

  test('the Continue rows stay in both menus', () {
    for (final f in [phoneBook, quick(phoneBook)]) {
      expect(flat(f), containsAll([BookMenuRow.removeFromContinue, BookMenuRow.removeSeriesFromContinue]));
    }
  });

  test('offline hides the Continue rows and the server actions', () {
    const offline = BookMenuFacts(offline: true, onContinueShelf: true, canDelete: true, canUpdateMetadata: true, bookOrbit: true);
    expect(flat(offline), isNot(contains(BookMenuRow.removeFromContinue)));
    expect(flat(offline), isNot(contains(BookMenuRow.delete)));
    expect(flat(offline), isNot(contains(BookMenuRow.collection)));
  });

  test('the long-press sheet: Read first, Book Details, no History or Info, no Edit on BookOrbit', () {
    final rows = flat(quick(phoneBook));
    expect(rows.first, BookMenuRow.read);
    expect(rows, contains(BookMenuRow.bookDetails));
    expect(rows, isNot(contains(BookMenuRow.history)));
    expect(rows, isNot(contains(BookMenuRow.bookInfo)));
    expect(rows, isNot(contains(BookMenuRow.editMetadata)));
  });

  test('the book page menu: no Read or Book Details, Info, History and Edit present', () {
    final rows = flat(phoneBook);
    expect(rows, isNot(contains(BookMenuRow.read)));
    expect(rows, isNot(contains(BookMenuRow.bookDetails)));
    expect(rows, containsAll([BookMenuRow.bookInfo, BookMenuRow.history, BookMenuRow.editMetadata]));
  });

  test('Audiobookshelf keeps Edit in the long-press sheet', () {
    const abs = BookMenuFacts(quick: true, canUpdateMetadata: true);
    expect(flat(abs), contains(BookMenuRow.editMetadata));
  });

  test('the long-press sheet has no Read on the web and no Save without phone plugins', () {
    final rows = flat(quick(phoneBook, web: true, lacksPhonePlugins: true));
    expect(rows, isNot(contains(BookMenuRow.read)));
    expect(rows, isNot(contains(BookMenuRow.saveToDevice)));
    // The page menu still saves there, as before.
    expect(flat(const BookMenuFacts(serverEbook: true, lacksPhonePlugins: true)), contains(BookMenuRow.saveToDevice));
  });

  test('sync position only on Audiobookshelf, online, in the page menu', () {
    expect(flat(const BookMenuFacts(syncPair: true)), contains(BookMenuRow.syncPosition));
    expect(flat(const BookMenuFacts(syncPair: true, bookOrbit: true)), isNot(contains(BookMenuRow.syncPosition)));
    expect(flat(const BookMenuFacts(syncPair: true, quick: true)), isNot(contains(BookMenuRow.syncPosition)));
  });

  test('groups are in order and Delete is alone at the end', () {
    final groups = bookMenuRows(phoneBook).where((g) => g.isNotEmpty).toList();
    expect(groups.last, [BookMenuRow.delete]);
    expect(groups[1], [BookMenuRow.saveToDevice, BookMenuRow.share]);
  });

  test('Mark finished is always offered', () {
    expect(flat(const BookMenuFacts()), [BookMenuRow.nowPlaying, BookMenuRow.playlist, BookMenuRow.finished, BookMenuRow.history]);
  });

  test('Share is offered for BookOrbit books online, on a phone, in both menus', () {
    expect(flat(phoneBook), contains(BookMenuRow.share));
    expect(flat(quick(phoneBook)), contains(BookMenuRow.share));
    expect(flat(const BookMenuFacts(bookOrbit: true)), contains(BookMenuRow.share));
    expect(flat(const BookMenuFacts()), isNot(contains(BookMenuRow.share)));
    expect(flat(const BookMenuFacts(bookOrbit: true, offline: true)), isNot(contains(BookMenuRow.share)));
    expect(flat(const BookMenuFacts(bookOrbit: true, web: true)), isNot(contains(BookMenuRow.share)));
    expect(flat(const BookMenuFacts(bookOrbit: true, lacksPhonePlugins: true)), isNot(contains(BookMenuRow.share)));
  });
}
