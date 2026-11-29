import 'strings.dart';

/// Telugu names for the catalogue's series. The server only speaks English and
/// titles never pass through the string table, so without this a Telugu
/// listener reads Telugu chrome around English names.
///
/// Keyed by the exact catalogue string: a server-side rename falls back to
/// English instead of showing a stale translation.
const Map<String, String> _teluguSeries = {
  'Adi Parvam': 'ఆది పర్వం',
  'Sabha Parvam': 'సభా పర్వం',
  'Aranya Parvam': 'అరణ్య పర్వం',
  'Virata Parvam': 'విరాట పర్వం',
  'Udyoga Parvam': 'ఉద్యోగ పర్వం',
  'Bheeshma Parvam': 'భీష్మ పర్వం',
  'Drona Parvam': 'ద్రోణ పర్వం',
  'Karna Parvam': 'కర్ణ పర్వం',
  'Salya Parvam': 'శల్య పర్వం',
  'Sauptika Parvam': 'సౌప్తిక పర్వం',
  'Stree Parvam': 'స్త్రీ పర్వం',
  'Shanti Parvam': 'శాంతి పర్వం',
  'Anushasana Parvam': 'అనుశాసన పర్వం',
  'Aswamedha Parvam': 'అశ్వమేధ పర్వం',
  'Ashramavasa Parvam': 'ఆశ్రమవాస పర్వం',
  'Mausala Parvam': 'మౌసల పర్వం',
  'Mahaprasthanika Parvam': 'మహాప్రస్థానిక పర్వం',
  'Svargarohana Parvam': 'స్వర్గారోహణ పర్వం',
  'Bala Kanda': 'బాల కాండ',
  'Ayodhya Kanda': 'అయోధ్య కాండ',
  'Aranya Kanda': 'అరణ్య కాండ',
  'Kishkindha Kanda': 'కిష్కింధ కాండ',
  'Sundara Kanda': 'సుందర కాండ',
  'Yuddha Kanda': 'యుద్ధ కాండ',
  'Bhagavad Gita': 'భగవద్గీత',
  'Srimad Bhagavatam': 'శ్రీమద్భాగవతం',
};

/// The catalogue writes episodes as `<series> — <n>`.
const String _dash = ' — ';

/// [english] in the listener's language, or unchanged when there is no
/// translation — an English name is better than a blank or a guess.
String seriesTitle(String english, Lang lang) {
  if (lang != Lang.te) return english;
  return _teluguSeries[english] ?? english;
}

/// An episode title in the listener's language. Only the series prefix is
/// translated; the number after the dash is carried over as-is. Anything not
/// in the catalogue's shape comes back exactly as it came in.
String itemTitle(String raw, Lang lang) {
  if (lang != Lang.te) return raw;
  final at = raw.indexOf(_dash);
  if (at <= 0) return raw;
  final te = _teluguSeries[raw.substring(0, at)];
  if (te == null) return raw;
  return '$te${raw.substring(at)}';
}
