// Fork-owned: reader additions wrapped around upstream's epubView.js, loaded
// right after it, so upstream's file keeps its own lines.
//
// Font faces: the reader font's @font-face is stamped into every document
// epub.js lays out (live, auto-scroll blind, sentence view). Upstream's file
// already calls window.__absorbApplyFontToDoc at those places, and every
// rendition's content hook calls markParagraphs, so both are pointed here.

function stampReaderFontFace(doc) {
  let style = doc.getElementById("absorb-fontface");
  if (!style && readerFontFace) {
    style = doc.createElement("style");
    style.id = "absorb-fontface";
    doc.head.appendChild(style);
  }
  if (style && style.textContent !== readerFontFace) style.textContent = readerFontFace;
}

function applyReaderFontFace(css) {
  readerFontFace = css;
  rendition.getContents().forEach(contents => stampReaderFontFace(contents.document));
  if (blindRendition) {
    blindRendition.getContents().forEach(contents => stampReaderFontFace(contents.document));
  }
}

window.__absorbApplyFontToDoc = stampReaderFontFace;

// Paragraphs are marked only where the publisher's styling is not overridden
// (fork/publisher-styling.js marks those itself), and every laid out
// document gets the reader font first.
var upstreamMarkParagraphs = markParagraphs;
markParagraphs = function (contents) {
  stampReaderFontFace(contents.document);
  if (!contents.absorbOverridePublisherStyling) upstreamMarkParagraphs(contents);
};

// Absorb patch: the app pictures the next page ahead of a turn, so the turn
// can show it at once instead of waiting for the page to turn. With the page
// covered by a picture of itself, this shows the next page for a moment
// without turning to it: epub.js is told to ignore the scroll, so nothing is
// reported or saved, and absorbPeekBack puts the page back. Anything that
// moves the page or asks where it is puts it back first (see
// setupRenditionBlocking). Only for a next page that is already laid out, and
// not for fixed-layout books, whose spreads turn two pages at a time; false
// otherwise.
var peekFrom = null;
var peekTo = null;
function absorbPeekNext() {
  var m = rendition && rendition.manager;
  if (!m || peekFrom !== null || !m.isPaginated || m.settings.axis !== "horizontal" ||
      m.settings.fullsize || m.settings.direction === "rtl" || scrolledFlow() ||
      (m.layout && m.layout.name === "pre-paginated") ||
      hasActiveSelection() || turnSlide) {
    return false;
  }
  var c = m.container;
  var page = (m.layout && m.layout.delta) || c.clientWidth;
  if (!page || c.scrollLeft + page + c.clientWidth > c.scrollWidth + 1) return false;
  peekFrom = c.scrollLeft;
  m.ignore = true;
  c.scrollLeft = peekFrom + page;
  peekTo = c.scrollLeft;
  return true;
}

// The same a page back, for a turn back: only within what is laid out, so
// not from the first page of a chapter.
function absorbPeekPrev() {
  var m = rendition && rendition.manager;
  if (!m || peekFrom !== null || !m.isPaginated || m.settings.axis !== "horizontal" ||
      m.settings.fullsize || m.settings.direction === "rtl" || scrolledFlow() ||
      (m.layout && m.layout.name === "pre-paginated") ||
      hasActiveSelection() || turnSlide) {
    return false;
  }
  var c = m.container;
  var page = (m.layout && m.layout.delta) || c.clientWidth;
  if (!page || c.scrollLeft - page < -1) return false;
  peekFrom = c.scrollLeft;
  m.ignore = true;
  c.scrollLeft = Math.max(0, peekFrom - page);
  peekTo = c.scrollLeft;
  return true;
}

// True when any part of the book has text selected. A finger held on the
// page asks this when it lifts: a held press that selected a word is not a
// tap, one that selected nothing still turns the page.
function absorbHasSelection() {
  function selected(win) {
    try {
      var sel = win && win.getSelection ? win.getSelection() : null;
      return !!sel && sel.rangeCount > 0 && !sel.getRangeAt(0).collapsed &&
        String(sel).length > 0;
    } catch (e) {
      return false;
    }
  }
  if (selected(window)) return true;
  try {
    var all = rendition ? rendition.getContents() : [];
    for (var i = 0; i < all.length; i++) {
      if (selected(all[i].window)) return true;
    }
  } catch (e) {}
  return false;
}

// True while the page is still exactly a page ahead, as absorbPeekNext left
// it: nothing has put it back or moved it since.
function absorbPeekHeld() {
  var m = rendition && rendition.manager;
  return !!m && peekFrom !== null && Math.abs(m.container.scrollLeft - peekTo) < 1;
}

function absorbPeekBack() {
  var m = rendition && rendition.manager;
  if (!m || peekFrom === null) return;
  // Back by the page it went ahead, from wherever it is now: epub.js
  // dropping a chapter on the left moves the scroll without a word.
  var c = m.container;
  m.ignore = true;
  c.scrollLeft = c.scrollLeft - (peekTo - peekFrom);
  peekFrom = null;
  peekTo = null;
}


// Anything that moves the page or asks where it is puts a peeked page back
// first: a jump, or a question of where the page is, while the next page is
// shown for its picture would start from, or answer with, that page.
var upstreamNext = next;
next = function () {
  absorbPeekBack();
  return upstreamNext.apply(this, arguments);
};
var upstreamPrevious = previous;
previous = function () {
  absorbPeekBack();
  return upstreamPrevious.apply(this, arguments);
};
var upstreamSetupRenditionBlocking = setupRenditionBlocking;
setupRenditionBlocking = function () {
  upstreamSetupRenditionBlocking.apply(this, arguments);
  if (typeof rendition === "undefined" || !rendition || !originalNext || rendition.__forkPeekBack) return;
  rendition.__forkPeekBack = true;
  ["reportLocation", "currentLocation", "display"].forEach(function (name) {
    var upstream = rendition[name];
    rendition[name] = function () {
      absorbPeekBack();
      return upstream.apply(rendition, arguments);
    };
  });
};
