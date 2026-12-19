/// Lower-cases [value] and removes Vietnamese tone marks, the same way as the
/// database function public.passy_fold, so "ban go" matches "Bàn gỗ".
String passyFold(String value) {
  final lower = value.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    out.write(_fold[char] ?? char);
  }
  return out.toString();
}

/// Whether [text] contains [term], ignoring case and Vietnamese tone marks.
bool passyMatches(String text, String term) {
  final needle = passyFold(term.trim());
  return needle.isEmpty || passyFold(text).contains(needle);
}

const _from = 'áàảãạắằẳẵặăấầẩẫậâéèẻẽẹếềểễệêíìỉĩịóòỏõọốồổỗộôớờởỡợơúùủũụứừửữựưýỳỷỹỵđ';
const _to = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
final Map<String, String> _fold = {
  for (var i = 0; i < _from.length; i++) _from[i]: _to[i],
  // Text typed with combining marks (decomposed form) loses the marks too.
  for (final mark in ['\u0300', '\u0301', '\u0303', '\u0309', '\u0323', '\u0306', '\u0302', '\u031b']) mark: '',
};
