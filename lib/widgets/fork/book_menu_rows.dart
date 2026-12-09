/// Which rows the book's menu shows, and in which groups. The book page's
/// More menu and the long-press sheet ([BookMenuFacts.quick]) share it.
///
/// Neither offers Send to E-Reader, local metadata or Goodreads, and a
/// phone ([BookMenuFacts.noNowPlaying]) gets nothing that adds a book to
/// Now Playing or takes it off.
library;

enum BookMenuRow {
  read,
  nowPlaying,
  collection,
  playlist,
  finished,
  preview,
  syncPosition,
  resetProgress,
  removeFromContinue,
  removeSeriesFromContinue,
  saveToDevice,
  share,
  bookDetails,
  bookInfo,
  history,
  fileInfo,
  editMetadata,
  delete,
}

/// What the menu needs to know about the book, the account and the device.
class BookMenuFacts {
  /// The long-press sheet rather than the book page's More menu.
  final bool quick;
  final bool noNowPlaying;
  final bool offline;
  final bool web;
  final bool lacksPhonePlugins;
  final bool bookOrbit;
  final bool admin;
  final bool podcastLibrary;

  /// An ebook this device can open.
  final bool readableEbook;

  /// The server's own ebook file entry, which saving needs.
  final bool serverEbook;
  final bool showPreview;
  final bool syncPair;
  final bool hasProgress;
  final bool onContinueShelf;
  final bool onContinueSeries;
  final bool showInfo;
  final bool hasItem;
  final bool canUpdateMetadata;
  final bool canDelete;

  const BookMenuFacts({
    this.quick = false,
    this.noNowPlaying = false,
    this.offline = false,
    this.web = false,
    this.lacksPhonePlugins = false,
    this.bookOrbit = false,
    this.admin = false,
    this.podcastLibrary = false,
    this.readableEbook = false,
    this.serverEbook = false,
    this.showPreview = false,
    this.syncPair = false,
    this.hasProgress = false,
    this.onContinueShelf = false,
    this.onContinueSeries = false,
    this.showInfo = false,
    this.hasItem = false,
    this.canUpdateMetadata = false,
    this.canDelete = false,
  });
}

/// The menu's rows in groups; the menu draws a rule between groups and
/// leaves out empty ones. Read leads the long-press sheet.
List<List<BookMenuRow>> bookMenuRows(BookMenuFacts f) {
  final online = !f.offline;
  final actions = <BookMenuRow>[
    if (f.quick && !f.web && f.readableEbook) BookMenuRow.read,
    if (!f.noNowPlaying) BookMenuRow.nowPlaying,
    if (online && !f.podcastLibrary && (f.admin || f.bookOrbit))
      BookMenuRow.collection,
    if (online && !f.bookOrbit) BookMenuRow.playlist,
    BookMenuRow.finished,
    if (f.showPreview) BookMenuRow.preview,
    // Audiobookshelf lines up the audiobook and its EPUB on the phone; on
    // BookOrbit sync lives in the Editions card.
    if (!f.quick && !f.bookOrbit && f.syncPair && online)
      BookMenuRow.syncPosition,
    if (f.hasProgress) BookMenuRow.resetProgress,
    if (f.onContinueShelf && online) BookMenuRow.removeFromContinue,
    if (f.onContinueSeries && online) BookMenuRow.removeSeriesFromContinue,
  ];
  return [
    actions,
    [
      if (f.serverEbook && !(f.quick && f.lacksPhonePlugins))
        BookMenuRow.saveToDevice,
      // A link to BookOrbit web's book page, through the phone's share sheet.
      if (f.bookOrbit && online && !f.web && !f.lacksPhonePlugins)
        BookMenuRow.share,
    ],
    [
      if (f.quick) BookMenuRow.bookDetails,
      if (f.showInfo) BookMenuRow.bookInfo,
      if (!f.quick && online) BookMenuRow.history,
      if (f.hasItem) BookMenuRow.fileInfo,
    ],
    // BookOrbit's long-press sheet leaves Edit to the book page.
    [
      if (f.canUpdateMetadata && online && !(f.quick && f.bookOrbit))
        BookMenuRow.editMetadata,
    ],
    [if (f.canDelete && online) BookMenuRow.delete],
  ];
}
