// Fork-owned word mode (speed reading) view. Paints one word into the
// sentence view's box (absorbSentenceView.forkBox), its focus letter held
// at the centre between guide marks, or the whole word centred. The parts
// are reused from word to word so nothing reflows or flickers.
(function () {
  var wordEl = null, innerCss = null;

  function part(r) { return wordEl.querySelector('[data-r="' + r + '"]'); }

  window.absorbForkWord = function (before, pivot, after, o) {
    if (!window.absorbSentenceView || !absorbSentenceView.forkBox) return false;
    var inner = absorbSentenceView.forkBox(o);
    if (!wordEl || !wordEl.isConnected || wordEl.parentNode !== inner) {
      innerCss = inner.style.cssText;
      inner.innerHTML = '';
      wordEl = document.createElement('div');
      wordEl.style.cssText = 'position:relative;width:100%;padding:28px 0;';
      var line = 'position:absolute;left:0;right:0;height:1px;';
      var tick = 'position:absolute;left:50%;width:2px;height:14px;margin-left:-1px;';
      wordEl.innerHTML =
        '<div data-r="lt" style="' + line + 'top:0"></div>' +
        '<div data-r="tt" style="' + tick + 'top:0"></div>' +
        '<div data-r="row" style="grid-template-columns:minmax(0,1fr) auto minmax(0,1fr);' +
          'align-items:baseline;white-space:nowrap;line-height:1.2;text-align:center;">' +
          '<span data-r="b" style="text-align:right;overflow:visible;"></span>' +
          '<span data-r="p"></span>' +
          '<span data-r="a" style="text-align:left;overflow:visible;"></span>' +
        '</div>' +
        '<div data-r="tb" style="' + tick + 'bottom:0"></div>' +
        '<div data-r="lb" style="' + line + 'bottom:0"></div>';
      inner.appendChild(wordEl);
    }
    // The word's middle sits at the chosen height on the screen.
    inner.style.cssText = 'position:absolute;left:28px;right:28px;overflow:visible;' +
      'top:' + Math.round((o.pos == null ? 0.5 : o.pos) * 100) + '%;transform:translateY(-50%);';
    var row = part('row');
    // Centred, the parts run on as one line of text; otherwise a grid pins
    // the focus letter to the middle column.
    row.style.display = o.align === 'center' ? 'block' : 'grid';
    row.style.fontFamily = o.family || 'inherit';
    row.style.fontSize = (o.size || 40) + 'px';
    row.style.color = o.color || '#000';
    part('b').textContent = before;
    part('p').textContent = pivot;
    part('p').style.color = o.pivot || '#e5484d';
    part('a').textContent = after;
    var marks = o.marks || 'lines';
    ['lt', 'lb', 'tt', 'tb'].forEach(function (r) {
      var shown = r.charAt(0) === 't' ? marks !== 'none' : marks === 'lines';
      // The page sheet clears every background with !important.
      part(r).style.setProperty('background-color', o.dim || o.color, 'important');
      part(r).style.visibility = shown ? 'visible' : 'hidden';
    });
    return true;
  };

  // Called by absorbSentenceView.set: clears the word for a sentence.
  window.absorbForkWordLeave = function (inner) {
    if (!wordEl || wordEl.parentNode !== inner) { wordEl = null; return false; }
    inner.innerHTML = '';
    if (innerCss != null) inner.style.cssText = innerCss;
    wordEl = null;
    return true;
  };
})();
