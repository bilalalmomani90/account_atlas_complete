/// Search helpers for "type the first letters and the matches narrow down".
/// Works for Arabic and English: case-insensitive, ignores Arabic diacritics/tatweel, and treats
/// alef forms (أ إ آ ا), ya (ى ي) and ta marbuta (ة ه) as the same letter.
String normalizeForSearch(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    if ((r >= 0x064B && r <= 0x065F) || r == 0x0670 || r == 0x0640) continue; // harakat, dagger alef, tatweel
    switch (r) {
      case 0x0623: // أ
      case 0x0625: // إ
      case 0x0622: // آ
      case 0x0671: // ٱ
        b.writeCharCode(0x0627); // ا
      case 0x0649: // ى
        b.writeCharCode(0x064A); // ي
      case 0x0629: // ة
        b.writeCharCode(0x0647); // ه
      default:
        b.writeCharCode(r);
    }
  }
  return b.toString();
}

final _splitter = RegExp(r'[\s@._\-/:+,;|()\[\]{}]+');

List<String> _words(String s) => normalizeForSearch(s).split(_splitter).where((w) => w.isNotEmpty).toList();

/// How well [fields] match [query]: lower is better, -1 = no match.
/// 0 = a field STARTS with the query, 1 = a word inside a field starts with it, 2 = contains it
/// (only for words of 3+ letters, so one or two typed letters show just what STARTS with them).
/// Several query words: every word must match something; the score is the worst of them.
/// An empty query matches everything with 0.
int searchScore(String query, List<String> fields) {
  final qs = normalizeForSearch(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (qs.isEmpty) return 0;
  final norm = [for (final f in fields) normalizeForSearch(f)];
  final words = [for (final f in fields) _words(f)];
  var worst = 0;
  for (final q in qs) {
    var best = -1;
    for (var i = 0; i < norm.length; i++) {
      int sc;
      if (norm[i].startsWith(q)) {
        sc = 0;
      } else if (words[i].any((w) => w.startsWith(q))) {
        sc = 1;
      } else if (q.length >= 3 && norm[i].contains(q)) {
        sc = 2;
      } else {
        continue;
      }
      if (best == -1 || sc < best) best = sc;
      if (best == 0) break;
    }
    if (best == -1) return -1;
    if (best > worst) worst = best;
  }
  return worst;
}

/// Keeps the matching items, best matches first (stable: equal scores keep their order).
List<T> searchFilter<T>(String query, Iterable<T> items, List<String> Function(T) fields) {
  if (normalizeForSearch(query).trim().isEmpty) return items.toList();
  final scored = <(int, int, T)>[];
  var i = 0;
  for (final it in items) {
    final sc = searchScore(query, fields(it));
    if (sc >= 0) scored.add((sc, i, it));
    i++;
  }
  scored.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  return [for (final x in scored) x.$3];
}
