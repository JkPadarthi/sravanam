/// Canonical recitation order for the epics in this library.
///
/// The catalogue's own `sort_order` follows the folder scan, which is
/// alphabetical — so Mahabharatam lists as Adi, Anushasana, Aranya, Ashramavasa…
/// which is not the order anyone recites it in. These tables are the order the
/// text itself has: eighteen parvas, six kandas.
library;

/// Each entry is a rank, with the spellings that appear in the archive.
const List<List<String>> _mahabharata = [
  ['adi'],
  ['sabha'],
  ['aranya', 'vana'],
  ['virata'],
  ['udyoga'],
  ['bheeshma', 'bhishma'],
  ['drona'],
  ['karna'],
  ['shalya', 'salya'],
  ['sauptika'],
  ['stri', 'stree'],
  ['shanti', 'santi'],
  ['anushasana'],
  ['aswamedha', 'ashvamedha', 'ashvamedhika', 'aswamedhika'],
  ['ashramavasika', 'ashramavasa', 'ashramavasika'],
  ['mausala'],
  ['mahaprasthanika'],
  ['svargarohana', 'swargarohana'],
  ['harivamsha', 'harivamsa'],
];

const List<List<String>> _ramayana = [
  ['bala'],
  ['ayodhya'],
  ['aranya', 'vana'],
  ['kishkindha', 'kiskindha'],
  ['sundara'],
  ['yuddha', 'lanka'],
  ['uttara'],
];

/// Words that say "this is a division", not "this is which division".
const Set<String> _stopwords = {
  'parvam',
  'parva',
  'parvan',
  'kanda',
  'kandam',
  'kandas',
  'the',
  'sri',
  'srimad',
};

/// Rank for a series inside its epic. Unknown titles sort after the known ones.
const int _unknown = 1000;

int _rankIn(List<List<String>> table, String title) {
  final key = _firstMeaningfulWord(title);
  if (key.isEmpty) return _unknown;
  for (var i = 0; i < table.length; i++) {
    if (table[i].contains(key)) return i;
  }
  return _unknown;
}

String _firstMeaningfulWord(String title) {
  final words = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z\u0C00-\u0C7F ]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !_stopwords.contains(w));
  return words.isEmpty ? '' : words.first;
}

/// Which epic a category belongs to, so `Aranya` is read as a kanda in one and a
/// parva in the other.
enum Epic { mahabharata, ramayana, other }

Epic epicOf(String category) {
  final c = category.toLowerCase();
  if (c.contains('ramayan')) return Epic.ramayana;
  if (c.contains('bharat')) return Epic.mahabharata;
  return Epic.other;
}

/// Traditional position of [title] within [category]: lower comes first.
int epicRank(String category, String title) {
  switch (epicOf(category)) {
    case Epic.mahabharata:
      return _rankIn(_mahabharata, title);
    case Epic.ramayana:
      return _rankIn(_ramayana, title);
    case Epic.other:
      return _unknown;
  }
}

/// Unix-style comparator for two series in the same epic.
int compareEpic(String categoryA, String titleA, String categoryB, String titleB) {
  final ra = epicRank(categoryA, titleA);
  final rb = epicRank(categoryB, titleB);
  if (ra != rb) return ra.compareTo(rb);
  return titleA.toLowerCase().compareTo(titleB.toLowerCase());
}
