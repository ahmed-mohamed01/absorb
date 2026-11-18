function readerBookDirection() {
  return book && book.package && book.package.metadata.direction === "rtl" ? "rtl" : "ltr";
}

async function readerSettingsExcerpt(includeText) {
  const contents = rendition && rendition.getContents()[0];
  const root = contents && contents.document.documentElement;
  const language = (root && (root.lang || root.getAttribute("xml:lang")))
    || book?.package?.metadata?.language || "";
  return { language, sentences: includeText ? await readerPreviewSentences() : [] };
}

async function readerPreviewSentences() {
  const location = rendition && rendition.location;
  if (!location || !location.start || !location.end) return [];
  const start = location.start.cfi;
  const end = location.end.cfi;
  if (!start || !end) return [];
  let range;
  if (location.start.index === location.end.index) {
    range = await book.getRange(makeRangeCfi(start, end));
  } else {
    const first = rendition.getRange(start);
    const last = rendition.getRange(end);
    if (first) {
      const document = first.startContainer.ownerDocument;
      range = document.createRange();
      range.selectNodeContents(document.body);
      range.setStart(first.startContainer, first.startOffset);
    }
    if (!range?.toString().trim() && last) {
      const document = last.endContainer.ownerDocument;
      range = document.createRange();
      range.selectNodeContents(document.body);
      range.setEnd(last.endContainer, last.endOffset);
    }
  }
  if (!range) return [];
  const text = range.toString().replace(/\s+/g, " ").trim().slice(0, 1000);
  if (!text) return [];
  let sentences;
  if (typeof Intl.Segmenter === "function") {
    const segmenter = new Intl.Segmenter(undefined, { granularity: "sentence" });
    sentences = [];
    for (const item of segmenter.segment(text)) {
      sentences.push(item.segment);
      if (sentences.length === 2) break;
    }
  } else {
    sentences = text.match(/[^.!?。！？]+[.!?。！？]*/g) || [text];
  }
  return sentences.slice(0, 2).map(sentence => {
    const excerpt = Array.from(sentence.trim());
    return excerpt.length > 140 ? excerpt.slice(0, 139).join("") + "…" : excerpt.join("");
  });
}

// Draw installed web fonts through the same browser that renders the book.
// [family] arrives as the quoted CSS string the @font-face rules declare.
async function readerFontLabel({ css, family, text, size, weight, color }) {
  const style = document.createElement("style");
  const alias = "absorb-settings-" + crypto.getRandomValues(new Uint32Array(1))[0];
  style.textContent = css.replaceAll(`font-family:${family}`, `font-family:"${alias}"`);
  document.head.append(style);
  try {
    const font = `${weight} ${size}px "${alias}"`;
    if (!(await document.fonts.load(font, text)).length) return null;
    const canvas = document.createElement("canvas");
    const context = canvas.getContext("2d");
    context.font = font;
    const width = Math.ceil(context.measureText(text).width) + 4;
    const scale = Math.min(window.devicePixelRatio || 1, 3);
    canvas.width = Math.ceil(width * scale);
    canvas.height = Math.ceil(size * 1.6 * scale);
    context.scale(scale, scale);
    context.font = font;
    context.fillStyle = color;
    context.textBaseline = "middle";
    context.fillText(text, 2, size * 0.8);
    return canvas.toDataURL("image/png").split(",")[1];
  } finally {
    style.remove();
  }
}

// The preview runs in its own WebView, so EPUB blob URLs must travel as data URLs.
async function readerPreviewBookFont() {
  const start = rendition?.location?.start?.cfi;
  const range = start && rendition.getRange(start);
  const doc = range?.startContainer?.ownerDocument;
  if (!doc?.body) return null;
  const node = range.startContainer;
  const element = node.nodeType === 1 ? node : node.parentElement;
  const font = doc.defaultView.getComputedStyle(element || doc.body).fontFamily;
  const normalize = family => family.trim().replace(/^['"]|['"]$/g, "").toLowerCase();
  const families = new Set(font.split(",").map(normalize));
  const faces = [];
  for (const sheet of doc.styleSheets) {
    let rules;
    try { rules = sheet.cssRules; } catch (_) { continue; }
    for (const rule of rules || []) {
      if (rule.type !== 5 || !families.has(normalize(rule.style.fontFamily))) continue;
      const base = sheet.href || doc.baseURI;
      faces.push(readerPreviewFontFace(rule.cssText, base));
    }
  }
  return { font, css: (await Promise.all(faces)).join("\n") };
}

async function readerPreviewFontFace(css, base) {
  const sources = [...css.matchAll(/url\(\s*(?:"([^"]*)"|'([^']*)'|([^)]*))\s*\)/gi)];
  const replacements = await Promise.all(sources.map(async ([original, doubleQuoted, singleQuoted, unquoted]) => {
    const value = doubleQuoted ?? singleQuoted ?? unquoted.trim();
    try {
      const url = new URL(value, base);
      if (url.protocol === "data:") return original;
      if (url.protocol !== "blob:") return 'url("data:,")';
      const blob = await (await fetch(url)).blob();
      const data = await new Promise((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(reader.result);
        reader.onerror = reject;
        reader.readAsDataURL(blob);
      });
      return `url("${data}")`;
    } catch (_) {
      return 'url("data:,")';
    }
  }));
  for (let index = sources.length - 1; index >= 0; index--) {
    const match = sources[index];
    css = css.slice(0, match.index) + replacements[index] + css.slice(match.index + match[0].length);
  }
  return css;
}
