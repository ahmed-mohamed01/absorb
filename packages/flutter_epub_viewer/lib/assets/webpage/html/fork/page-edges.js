// Fork-owned: page turns land exactly on a page edge.
//
// The browser rounds scrollLeft to whole device pixels. When a page is not a
// whole number of device pixels (410 CSS px at a 2.28125 pixel ratio is 935.3),
// epub.js stepping `scrollLeft += delta` loses a fraction of a pixel on every
// turn. The error grows until snapToPageBoundary corrects it past 2 px, and
// the text visibly jumps sideways right after a turn. Aligning to the nearest
// page after every epub.js scroll keeps the error under one device pixel and
// stops it adding up.
(function () {
  function alignToPage(manager) {
    var s = manager.settings || {};
    var c = manager.container;
    var layout = manager.layout;
    if (!c || s.fullsize || s.axis !== "horizontal" || s.direction === "rtl" || !manager.isPaginated) return;
    if (!layout || layout.name === "pre-paginated" || !(layout.delta > 0)) return;
    // A page held by a finger is between pages on purpose.
    if (window.turnDragActive) return;
    c.scrollLeft = Math.round(c.scrollLeft / layout.delta) * layout.delta;
  }

  var Manager = ePub.Rendition.prototype.requireManager("default");
  var scrollBy = Manager.prototype.scrollBy;
  var scrollTo = Manager.prototype.scrollTo;
  Manager.prototype.scrollBy = function (x, y, silent) {
    scrollBy.call(this, x, y, silent);
    if (x) alignToPage(this);
  };
  Manager.prototype.scrollTo = function (x, y, silent) {
    scrollTo.call(this, x, y, silent);
    alignToPage(this);
  };

  // The next-page picture (epubView.js) steps a page ahead by hand. Land it
  // where a real turn would, so the picture matches the turned page, and
  // record that spot so absorbPeekHeld and absorbPeekBack measure from it.
  var peekNext = absorbPeekNext;
  absorbPeekNext = function () {
    if (!peekNext()) return false;
    alignToPage(rendition.manager);
    peekTo = rendition.manager.container.scrollLeft;
    return true;
  };
  var peekPrev = absorbPeekPrev;
  absorbPeekPrev = function () {
    if (!peekPrev()) return false;
    alignToPage(rendition.manager);
    peekTo = rendition.manager.container.scrollLeft;
    return true;
  };
})();
