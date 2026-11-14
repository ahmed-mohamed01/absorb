// Fork-owned styling for the live EPUB rendition and its auto-scroll preview.
function publisherOverrideView() {
  const IframeView = ePub.Rendition.prototype.requireView("iframe");
  return class extends IframeView {
    async load(markup) {
      const contents = await super.load(markup);
      stampReaderFontFace(contents.document);
      if (this.layout.name === "pre-paginated" ||
          this.section.properties.some(prop => /^(rendition:)?layout-pre-paginated$/.test(prop))) {
        return contents;
      }
      markParagraphs(contents);
      preparePublisherOverride(contents);
      applyPublisherOverride(contents);
      // Measure the initial location with the selected font.
      if (readerFontFace && contents.document.fonts) await contents.document.fonts.ready;
      return contents;
    }
  };
}

function clearReaderTheme(...renditions) {
  for (const reader of renditions) {
    reader?.getContents().forEach(contents => {
      contents.document.getElementById("epubjs-inserted-css-user-theme")?.remove();
    });
  }
}

const publisherOverrideTargets = new WeakMap();
const publisherInlineStyles = new WeakMap();
const proseSelector = "p, .absorb-p, [data-absorb-prose]";
const protectedLayout = "blockquote, ul, ol, dl, table, figure, pre, code, svg, math, aside";

function setReaderStyles(element, rules) {
  Object.entries(rules).forEach(([property, value]) => {
    element.style.setProperty(property, value, "important");
  });
}

function preparePublisherOverride(contents) {
  const { document: doc } = contents;
  const body = doc.body;
  if (!body) return;
  contents.absorbOverridePublisherStyling = true;
  // Some converted books use block spans or put text directly in sections.
  // Mark existing elements only, so the EPUB's location paths still resolve.
  const win = contents.window;
  for (const el of body.querySelectorAll("section, article, main, div, span")) {
    if (el.closest("p, " + protectedLayout)) continue;
    const directText = Array.from(el.childNodes).some(node =>
      node.nodeType === 3 && node.textContent.trim());
    const layout = win.getComputedStyle(el).display;
    if (layout === "inline" || layout === "contents" || layout === "none") continue;
    const blockSpan = el.localName === "span" && el.textContent.trim();
    if (directText || blockSpan) {
      el.setAttribute("data-absorb-prose", "");
      // The legacy div heuristic treats a wrapper of spans as a paragraph.
      // Once its block spans are recognized, space those spans individually.
      if (blockSpan) el.parentElement.closest(".absorb-p")?.classList.remove("absorb-p");
    }
  }
  const paragraphs = [...body.querySelectorAll(proseSelector)]
    .filter(el => !el.closest("pre, code, svg, math, table"));
  const containers = new Set();
  paragraphs.forEach(paragraph => {
    if (paragraph.closest(protectedLayout)) return;
    for (let el = paragraph; el && el !== body; el = el.parentElement) {
      containers.add(el);
    }
  });
  // Publisher gutters can live on paragraphs, nested chapter containers or
  // the root. Keep the rendition's own column width and gap on the body.
  const resetGutters = {
    "margin-inline": "0",
    "padding-inline": "0",
    "width": "auto",
    "min-width": "0",
    "max-width": "none",
    "inline-size": "auto",
    "min-inline-size": "0",
    "max-inline-size": "none",
  };
  setReaderStyles(doc.documentElement, { ...resetGutters, "margin-block": "0", "padding-block": "0" });
  setReaderStyles(body, {
    "margin-inline": "0",
    "margin-block": "0",
    "min-width": "0",
    "max-width": "none",
    "min-inline-size": "0",
    "max-inline-size": "none",
  });
  // Let epub.js set its own width, height and column dimensions.
  ["width", "height", "inline-size", "block-size", "padding", "padding-inline", "padding-block"].forEach(
    property => body.style.removeProperty(property));
  containers.forEach(el => {
    setReaderStyles(el, resetGutters);
    if (!el.matches(proseSelector)) {
      setReaderStyles(el, { "margin-block": "0", "padding-block": "0" });
    }
  });
  const proseBlocks = proseSelector + ", li, dt, dd, blockquote";
  const prose = [...body.querySelectorAll(`${proseBlocks}, :is(${proseBlocks}) *`)]
    .filter(el => !el.closest("pre, code, svg, math, table, h1, h2, h3, h4, h5, h6"));
  const headings = "h1, h2, h3, h4, h5, h6";
  const headingText = [...body.querySelectorAll(`${headings}, :is(${headings}) :is(span, a, em, strong)`)];
  const fontTargets = [body, ...prose, ...headingText];
  publisherOverrideTargets.set(contents, { paragraphs, prose, fontTargets });
}

function applyPublisherOverride(contents) {
  const targets = publisherOverrideTargets.get(contents);
  if (!targets || !publisherStyle) return;
  const { fontFamily, lineHeight, paragraphSpacing, verticalMargin, typography = {} } = publisherStyle;
  const body = contents.document.body;
  const rules = { "font-size": `${lastTheme.fontSize}px`, "line-height": lineHeight };
  setReaderStyles(body, rules);
  setReaderStyles(body, { "padding-top": `${verticalMargin}px`, "padding-bottom": `${verticalMargin}px` });
  targets.prose.forEach(el => setReaderStyles(el, rules));

  // Original font and Book's own paragraph spacing restore the publisher's
  // inline values. Keep their priorities so these settings work both ways.
  targets.fontTargets.forEach(el => setOptionalReaderStyle(el, "font-family", fontFamily));
  const spacing = paragraphSpacing == null ? null : `${paragraphSpacing}em`;
  for (const property of ["letter-spacing", "word-spacing", "hyphens", "-webkit-hyphens"]) {
    targets.prose.forEach(el => setOptionalReaderStyle(el, property, typography[property]));
  }
  targets.paragraphs.forEach(el => {
    setOptionalReaderStyle(el, "text-indent", typography["text-indent"]);
    setOptionalReaderStyle(el, "margin-block-start", spacing == null ? null : "0");
    setOptionalReaderStyle(el, "margin-block-end", spacing);
    setOptionalReaderStyle(el, "padding-block-start", spacing == null ? null : "0");
    setOptionalReaderStyle(el, "padding-block-end", spacing == null ? null : "0");
  });
}

function setOptionalReaderStyle(element, property, value) {
  let original = publisherInlineStyles.get(element);
  if (!original) publisherInlineStyles.set(element, original = new Map());
  if (value != null) {
    if (!original.has(property)) {
      original.set(property, [element.style.getPropertyValue(property), element.style.getPropertyPriority(property)]);
    }
    element.style.setProperty(property, value, "important");
  } else if (original.has(property)) {
    element.style.setProperty(property, ...original.get(property));
    original.delete(property);
  }
}
