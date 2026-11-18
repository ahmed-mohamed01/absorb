/// EPUB CFI ordering, enough to tell whether a point lies on a shown page.
library;

typedef _CfiPoint = ({List<int> steps, int offset});

/// The node steps and character offset of [cfi], or null if it can't be read.
/// A range CFI is read as its start point.
_CfiPoint? _parseCfi(String cfi) {
  var body = cfi.trim();
  final open = body.indexOf('(');
  final close = body.lastIndexOf(')');
  if (open != -1 && close > open) body = body.substring(open + 1, close);
  final parts = body.split(',');
  if (parts.length >= 2) body = parts[0] + parts[1];
  // Id assertions and spatial/temporal offsets don't change the order.
  body = body.replaceAll(RegExp(r'\[[^\]]*\]'), '');
  final extra = body.indexOf(RegExp(r'[~@]'));
  if (extra != -1) body = body.substring(0, extra);
  var offset = 0;
  final colon = body.lastIndexOf(':');
  if (colon != -1) {
    final value = int.tryParse(body.substring(colon + 1));
    if (value == null) return null;
    offset = value;
    body = body.substring(0, colon);
  }
  final steps = <int>[];
  for (final step in body.replaceAll('!', '').split('/')) {
    if (step.isEmpty) continue;
    final value = int.tryParse(step);
    if (value == null) return null;
    steps.add(value);
  }
  if (steps.isEmpty) return null;
  return (steps: steps, offset: offset);
}

/// Book order of two CFIs: negative, zero or positive, or null when either
/// can't be read.
int? compareCfi(String a, String b) {
  final x = _parseCfi(a);
  final y = _parseCfi(b);
  if (x == null || y == null) return null;
  final shared = x.steps.length < y.steps.length
      ? x.steps.length
      : y.steps.length;
  for (var i = 0; i < shared; i++) {
    final order = x.steps[i].compareTo(y.steps[i]);
    if (order != 0) return order;
  }
  // A node comes before what is inside it.
  final depth = x.steps.length.compareTo(y.steps.length);
  if (depth != 0) return depth;
  return x.offset.compareTo(y.offset);
}

/// Whether [cfi] lies on the page running from [start] to [end]. False when
/// any of them can't be read.
bool cfiOnPage(String cfi, String start, String end) {
  final afterStart = compareCfi(start, cfi);
  final beforeEnd = compareCfi(cfi, end);
  return afterStart != null &&
      beforeEnd != null &&
      afterStart <= 0 &&
      beforeEnd <= 0;
}
