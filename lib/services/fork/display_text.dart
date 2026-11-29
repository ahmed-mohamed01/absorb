/// Story guide text as the app shows it. Guides keep terms in lower case
/// ("combat override module") and short descriptions as fragments; on
/// screen a name starts with a capital and a description reads as a
/// sentence. The guide's own text is left as it is for matching.
library;

final _endsInWord = RegExp(r'[\p{L}\p{N})]$', unicode: true);

/// [text] with its first letter in upper case.
String capitaliseFirst(String text) {
  if (text.isEmpty) return text;
  final first = String.fromCharCode(text.runes.first);
  return first.toUpperCase() + text.substring(first.length);
}

/// [text] trimmed, capitalised, and closed with a full stop when it ends
/// mid-word rather than with its own punctuation.
String tidyLine(String text) {
  final line = capitaliseFirst(text.trim());
  return _endsInWord.hasMatch(line) ? '$line.' : line;
}
