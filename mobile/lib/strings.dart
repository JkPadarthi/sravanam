import 'package:flutter/widgets.dart';

/// Two languages, one map each. A missing Telugu key falls back to English
/// rather than showing a raw identifier to a listener.
enum Lang { en, te }

class S {
  const S(this.lang);

  final Lang lang;

  static const Map<String, String> _en = {
    'tagline': 'Telugu pravachanam, free for everyone.',
    'lede': 'Ad-free listening that remembers where you stopped — on every device.',
    'signIn': 'Sign in',
    'createAccount': 'Create account',
    'name': 'Name',
    'email': 'Email',
    'password': 'Password',
    'passwordHint': 'At least 8 characters.',
    'createCta': 'Create my account',
    'noAccount': 'New here? Create an account',
    'haveAccount': 'Already have an account? Sign in',
    'signOut': 'Sign out',
    'privacy': 'Privacy policy',
    'dataDeletion': 'How to delete your data',
    'deleteAccount': 'Delete account',
    'deleteAccountBody':
        'This removes your account, listening positions, download records and requests from the server. It cannot be undone.',
    'deleteAccountConfirm': 'Delete permanently',
    'lockScreen': 'Lock screen',
    'signOutBody': 'Your resume positions stay on the server and come back when you sign in again.',
    'home': 'Home',
    'library': 'Library',
    'allFilter': 'All',
    'inProgress': 'In progress',
    'sort': 'Sort',
    'sortTraditional': 'Krama — epic order',
    'sortAz': 'A to Z',
    'sortEpisodes': 'Most episodes',
    'sortDuration': 'Longest',
    'sortRecent': 'Recently played',
    'seriesWord': 'series',
    'continueLabel': 'Continue',
    'upNext': 'Up next',
    'seriesDone': 'You have finished this series',
    'downloads': 'Downloads',
    'markListened': 'Mark as listened',
    'unmarkListened': 'Mark as not listened',
    'markFail': 'Could not update that — try again.',
    'requests': 'Requests',
    'settings': 'Settings',
    'continueListening': 'Continue listening',
    'allSeries': 'All series',
    'noContinue': 'Nothing in progress yet. Pick a series and start listening.',
    'noSeries': 'The library is empty right now.',
    'nothingMatches': 'Nothing matches that search.',
    'searchHint': 'Search the library',
    'episodes': 'episodes',
    'all': 'All',
    'episode': 'Episode',
    'play': 'Play',
    'pause': 'Pause',
    'resume': 'Resume',
    'next': 'Next episode',
    'previous': 'Previous episode',
    'back30': 'Back 30 seconds',
    'fwd30': 'Forward 30 seconds',
    'speed': 'Speed',
    'sleep': 'Sleep',
    'sleepTimer': 'Sleep timer',
    'sleepOff': 'Off',
    'sleepEndOfEpisode': 'End of episode',
    'download': 'Download',
    'downloading': 'Downloading',
    'downloaded': 'Downloaded',
    'removeDownload': 'Remove download',
    // Notification titles. {n}/{m} are substituted by the caller, because word
    // order differs between the languages and S stays a plain lookup.
    'dlNoticeSweep': 'Downloading {n} of {m} chapters',
    'dlNoticeOne': 'Downloading 1 chapter',
    'dlNoticeMany': 'Downloading {n} chapters',
    'playNext': 'Play',
    'requestTitle': 'Request a discourse',
    'requestLede': 'Ask for a series or a discourse. It goes straight to the person who maintains the library.',
    'requestFieldTitle': 'What would you like to hear?',
    'requestFieldNotes': 'Notes (optional)',
    'sendRequest': 'Send request',
    'myRequests': 'My requests',
    'noRequests': 'No requests yet. Ask for anything you are missing.',
    'requestSent': 'Request sent. Thank you.',
    'statusOpen': 'Open',
    'statusAccepted': 'Accepted',
    'statusAdded': 'Added',
    'statusDeclined': 'Declined',
    'appearance': 'Appearance',
    'dark': 'Dark',
    'light': 'Light',
    'system': 'System',
    'language': 'Language',
    'english': 'English',
    'telugu': 'తెలుగు',
    'account': 'Account',
    'about': 'About',
    'version': 'Version',
    'storage': 'Storage',
    'clearDownloads': 'Remove all downloads',
    'downloadAll': 'Download all',
    'downloadingAll': 'Downloading',
    'cancelBulk': 'Cancel',
    'removeAllDownloads': 'Remove all downloads',
    'allDownloaded': 'All chapters downloaded',
    'partialDownloaded': 'Downloaded',
    'clearDownloadsBody': 'This deletes the audio files stored on this phone. Nothing is lost from the library.',
    'cancel': 'Cancel',
    'remove': 'Remove',
    'retry': 'Retry',
    'offline': 'Offline',
    'finished': 'Finished',
    'minutes': 'min',
    'hoursShort': 'h',
    'a11yCover': 'Cover art',
    'a11yAvatar': 'Account',
    'signInFailed': 'Could not sign in',
    'registerFailed': 'Could not create the account',
    'emptyField': 'Please fill in every field.',
    'badEmail': 'That does not look like an email address.',
    'shortPassword': 'Use at least 8 characters.',
    'freeNote': 'Audio comes from publicly available pravachanam; source links stay open.',
    'nowPlaying': 'Now playing',
    'nothingPlaying': 'Nothing playing',
    'queueEmpty': 'Nothing queued',
    'deleteAccountNote': 'To delete your account, write to the address in Settings → About.',
  };

  static const Map<String, String> _te = {
    'tagline': 'తెలుగు ప్రవచనం, అందరికీ ఉచితం.',
    'lede': 'ప్రకటనలు లేని వినికిడి — మీరు ఆపిన చోటి నుండే, ప్రతి పరికరంలో.',
    'signIn': 'సైన్ ఇన్',
    'createAccount': 'ఖాతా సృష్టించండి',
    'name': 'పేరు',
    'email': 'ఇమెయిల్',
    'password': 'పాస్‌వర్డ్',
    'passwordHint': 'కనీసం 8 అక్షరాలు.',
    'createCta': 'ఖాతా సృష్టించండి',
    'noAccount': 'కొత్తవారా? ఖాతా సృష్టించండి',
    'haveAccount': 'ఇప్పటికే ఖాతా ఉందా? సైన్ ఇన్',
    'signOut': 'సైన్ అవుట్',
    'privacy': 'గోప్యతా విధానం',
    'dataDeletion': 'మీ డేటాను తొలగించడం ఎలా',
    'deleteAccount': 'ఖాతా తొలగించండి',
    'deleteAccountBody':
        'ఇది మీ ఖాతా, విన్న స్థానాలు, డౌన్‌లోడ్ రికార్డులు మరియు అభ్యర్థనలను సర్వర్ నుండి తొలగిస్తుంది. ఇది వెనక్కి తీసుకోలేరు.',
    'deleteAccountConfirm': 'శాశ్వతంగా తొలగించండి',
    'lockScreen': 'లాక్ స్క్రీన్',
    'home': 'హోమ్',
    'library': 'గ్రంథాలయం',
    'allFilter': 'అన్నీ',
    'inProgress': 'కొనసాగుతున్నవి',
    'sort': 'క్రమం',
    'sortTraditional': 'క్రమం — కాండ/పర్వ వరుస',
    'sortAz': 'అ → హ',
    'sortEpisodes': 'ఎక్కువ భాగాలు',
    'sortDuration': 'అత్యధిక నిడివి',
    'sortRecent': 'ఇటీవల విన్నవి',
    'seriesWord': 'సిరీస్‌లు',
    'continueLabel': 'కొనసాగించండి',
    'upNext': 'తదుపరి',
    'seriesDone': 'ఈ సిరీస్ పూర్తయింది',
    'downloads': 'డౌన్‌లోడ్‌లు',
    'markListened': 'విన్నట్టు గుర్తించండి',
    'unmarkListened': 'వినలేదని గుర్తించండి',
    'markFail': 'అది మార్చలేకపోయాం — మళ్ళీ ప్రయత్నించండి.',
    'requests': 'అభ్యర్థనలు',
    'settings': 'సెట్టింగ్‌లు',
    'continueListening': 'వినడం కొనసాగించండి',
    'allSeries': 'అన్ని సిరీస్‌లు',
    'noContinue': 'ఇంకా ఏదీ ప్రారంభించలేదు. ఒక సిరీస్ ఎంచుకుని వినడం మొదలుపెట్టండి.',
    'noSeries': 'గ్రంథాలయం ఇప్పుడు ఖాళీగా ఉంది.',
    'searchHint': 'గ్రంథాలయంలో వెతకండి',
    'episodes': 'భాగాలు',
    'all': 'అన్నీ',
    'episode': 'భాగం',
    'play': 'ప్లే',
    'pause': 'ఆపు',
    'resume': 'కొనసాగించు',
    'next': 'తదుపరి భాగం',
    'previous': 'మునుపటి భాగం',
    'speed': 'వేగం',
    'sleep': 'నిద్ర',
    'sleepTimer': 'నిద్ర టైమర్',
    'sleepOff': 'ఆఫ్',
    'sleepEndOfEpisode': 'భాగం ముగిసే వరకు',
    'download': 'డౌన్‌లోడ్',
    'downloading': 'డౌన్‌లోడ్ అవుతోంది',
    'downloaded': 'డౌన్‌లోడ్ అయింది',
    'removeDownload': 'డౌన్‌లోడ్ తొలగించు',
    'dlNoticeSweep': '{m} అధ్యాయాలలో {n}వది డౌన్‌లోడ్ అవుతోంది',
    'dlNoticeOne': '1 అధ్యాయం డౌన్‌లోడ్ అవుతోంది',
    'dlNoticeMany': '{n} అధ్యాయాలు డౌన్‌లోడ్ అవుతున్నాయి',
    'requestTitle': 'ప్రవచనం కోరండి',
    'requestFieldTitle': 'మీరు ఏమి వినాలనుకుంటున్నారు?',
    'requestFieldNotes': 'గమనికలు (ఐచ్ఛికం)',
    'sendRequest': 'అభ్యర్థన పంపండి',
    'myRequests': 'నా అభ్యర్థనలు',
    'noRequests': 'ఇంకా అభ్యర్థనలు లేవు.',
    'requestSent': 'అభ్యర్థన పంపబడింది. ధన్యవాదాలు.',
    'statusOpen': 'తెరిచి ఉంది',
    'statusAccepted': 'అంగీకరించబడింది',
    'statusAdded': 'జోడించబడింది',
    'statusDeclined': 'తిరస్కరించబడింది',
    'appearance': 'రూపం',
    'dark': 'డార్క్',
    'light': 'లైట్',
    'system': 'సిస్టమ్',
    'language': 'భాష',
    'account': 'ఖాతా',
    'about': 'గురించి',
    'version': 'వెర్షన్',
    'storage': 'నిల్వ',
    'clearDownloads': 'అన్ని డౌన్‌లోడ్‌లు తొలగించు',
    'downloadAll': 'అన్నీ డౌన్‌లోడ్ చేయండి',
    'downloadingAll': 'డౌన్‌లోడ్ అవుతోంది',
    'cancelBulk': 'రద్దు',
    'removeAllDownloads': 'అన్ని డౌన్‌లోడ్‌లు తొలగించండి',
    'allDownloaded': 'అన్ని అధ్యాయాలు డౌన్‌లోడ్ అయ్యాయి',
    'partialDownloaded': 'డౌన్‌లోడ్ అయింది',
    'cancel': 'రద్దు',
    'remove': 'తొలగించు',
    'retry': 'మళ్లీ ప్రయత్నించండి',
    'offline': 'ఆఫ్‌లైన్',
    'finished': 'పూర్తయింది',
    'minutes': 'నిమి',
    'nowPlaying': 'ఇప్పుడు వింటున్నది',
    'nothingPlaying': 'ఏమీ వినిపించడం లేదు',
    'freeNote': 'ఆడియో బహిరంగంగా లభ్యమయ్యే ప్రవచనాల నుండి; మూల లింకులు తెరిచే ఉంటాయి.',
  };

  String call(String key) {
    final map = lang == Lang.te ? _te : _en;
    return map[key] ?? _en[key] ?? key;
  }

  /// Status chip labels arrive from the API as `open|accepted|added|declined`.
  String status(String raw) {
    switch (raw) {
      case 'open':
        return call('statusOpen');
      case 'accepted':
        return call('statusAccepted');
      case 'added':
        return call('statusAdded');
      case 'declined':
        return call('statusDeclined');
      default:
        return raw;
    }
  }
}

/// `1 episode` / `12 episodes`, in whichever language is active.
String episodeCount(S s, int n) {
  if (s.lang == Lang.te) return '$n ${s('episodes')}';
  return n == 1 ? '1 episode' : '$n episodes';
}

/// `3 h 12 min` from seconds.
String humanDuration(double seconds, S s) {
  final total = seconds.isFinite && seconds > 0 ? seconds.round() : 0;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  if (h == 0) return '$m ${s('minutes')}';
  if (m == 0) return '$h ${s('hoursShort')}';
  return '$h ${s('hoursShort')} $m ${s('minutes')}';
}

/// `12:34` or `1:02:03` — the player's clock format.
String clock(double seconds) {
  final total = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final sec = total % 60;
  final mm = m.toString().padLeft(h > 0 ? 2 : 1, '0');
  final ss = sec.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

/// `840 KB`, `12.3 MB`, `170 MB`, `1.25 GB`. One decimal under 100 MB, because
/// a download crawling from 12 to 13 MB should visibly move.
String humanSize(int bytes) {
  const mb = 1024 * 1024;
  if (bytes <= 0) return '0 MB';
  if (bytes < mb) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 100 * mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  if (bytes < 1024 * mb) return '${(bytes / mb).toStringAsFixed(0)} MB';
  return '${(bytes / (1024 * mb)).toStringAsFixed(2)} GB';
}

/// One place to get strings from, so screens read `s('home')`.
extension StringsX on BuildContext {
  S get s => _SravanamStrings.of(this);
}

/// Simple inherited holder — the app state widget provides it.
class _SravanamStrings extends InheritedWidget {
  const _SravanamStrings({required this.value, required super.child});

  final S value;

  static S of(BuildContext context) {
    final w = context.dependOnInheritedWidgetOfExactType<_SravanamStrings>();
    return w?.value ?? const S(Lang.en);
  }

  @override
  bool updateShouldNotify(_SravanamStrings oldWidget) => oldWidget.value.lang != value.lang;
}

class StringsProvider extends StatelessWidget {
  const StringsProvider({super.key, required this.lang, required this.child});

  final Lang lang;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _SravanamStrings(value: S(lang), child: child);
}
