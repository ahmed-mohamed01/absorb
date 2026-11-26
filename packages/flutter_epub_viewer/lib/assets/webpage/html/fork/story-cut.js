// Fork-owned: where the reader is in a section's raw text, for BookOrbit
// story guides. Raw text and flattening follow rawSectionText and
// flattenSectionText in BookOrbit's server/src/modules/story-guides/text/
// section-text.ts exactly; anchors only line up while they agree.

function forkStoryRoot(doc) {
  if (doc.body) return doc.body;
  var html = doc.documentElement;
  if (!html) return null;
  for (var child = html.firstChild; child; child = child.nextSibling) {
    if (child.nodeType === 1 && child.localName === "body") return child;
  }
  return html;
}

function forkStoryTextNodes(root) {
  var doc = root.ownerDocument || root;
  var walker = doc.createTreeWalker(root, NodeFilter.SHOW_TEXT, null, false);
  var nodes = [];
  var node;
  while ((node = walker.nextNode())) {
    var parent = node.parentElement;
    if (parent && parent.closest("script, style")) continue;
    nodes.push(node);
  }
  return nodes;
}

function forkStoryRawText(doc) {
  var root = forkStoryRoot(doc);
  if (!root) return "";
  return forkStoryTextNodes(root)
    .map(function (node) { return node.nodeValue || ""; })
    .join("");
}

function forkStoryFlatten(text) {
  return text.replace(/\s+/g, " ").replace(/[​­⁠﻿]/g, "").trim();
}

window.forkStorySectionText = async function (index) {
  var section = book.spine.get(index);
  if (!section) return null;
  var ownLoad = !section.contents;
  try {
    await section.load(book.load.bind(book));
    var raw = forkStoryRawText(section.document);
    return { index: index, chars: raw.length, flat: forkStoryFlatten(raw) };
  } catch (e) {
    return null;
  } finally {
    // A section someone else loaded (search, rendering) stays loaded for them.
    if (ownLoad) section.unload();
  }
};

// Whether text node `node` lies at or after the boundary (container, offset),
// where container is an element and offset a child position.
function forkStoryPastBoundary(node, container, offset) {
  var after = offset < container.childNodes.length ? container.childNodes[offset] : null;
  if (after) {
    return node === after || (after.compareDocumentPosition(node) & Node.DOCUMENT_POSITION_FOLLOWING) !== 0;
  }
  var position = container.compareDocumentPosition(node);
  return (position & Node.DOCUMENT_POSITION_FOLLOWING) !== 0 &&
    (position & Node.DOCUMENT_POSITION_CONTAINED_BY) === 0;
}

// Raw-text offset of a range end, summed over the live text nodes every time:
// read-along splits and wraps text nodes, so a cached node map goes stale.
// Null when the end is not in the walked text, so the cut fails closed.
function forkStoryLiveOffset(root, nodes, container, offset) {
  if (!container || !root.contains(container)) return null;
  var total = 0;
  for (var i = 0; i < nodes.length; i++) {
    var node = nodes[i];
    if (container.nodeType === 3) {
      if (node === container) return total + offset;
    } else if (forkStoryPastBoundary(node, container, offset)) {
      return total;
    }
    total += node.nodeValue.length;
  }
  return container.nodeType === 3 ? null : total;
}

// A quote places only when its last occurrence ends by the page end, so no
// later repeat of the same words can be mistaken for an earlier one.
function forkStoryPlaced(text, quotes, pageEnd) {
  var placed = [];
  quotes.forEach(function (q) {
    if (typeof q !== "string" || q.length === 0) return;
    var last = text.lastIndexOf(q);
    if (last >= 0 && last + q.length <= pageEnd) placed.push(q);
  });
  return placed;
}

window.forkStoryPageEnd = function (quotesJson) {
  var index = null;
  try {
    var end = rendition.location && rendition.location.end;
    index = end ? end.index : null;
    if (typeof index !== "number") return { index: null, o: null };
    var contents = rendition.getContents().filter(function (c) {
      return c.sectionIndex === index;
    })[0];
    if (!contents) return { index: index, o: null };
    var range = contents.range(end.cfi);
    var root = range && forkStoryRoot(contents.document);
    if (!root) return { index: index, o: null };
    var nodes = forkStoryTextNodes(root);
    var o = forkStoryLiveOffset(root, nodes, range.endContainer, range.endOffset);
    if (o === null) return { index: index, o: null };
    var text = nodes.map(function (node) { return node.nodeValue; }).join("");
    var quotes = typeof quotesJson === "string" ? JSON.parse(quotesJson) : quotesJson || [];
    return { index: index, liveChars: text.length, o: o, placed: forkStoryPlaced(text, quotes, o) };
  } catch (e) {
    return { index: index, o: null };
  }
};
