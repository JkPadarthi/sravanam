import 'package:flutter/widgets.dart';

import 'api.dart';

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
    'deleteAccountNote': 'To delete your account, write to the address in Settings → About.',    // ---- errors: one plain sentence each, never a raw exception
    'errNetwork': "Can't reach Sravanam. Check your internet and try again.",
    'errSessionEnded': 'You were signed out on this phone. Please sign in again.',
    'errBadLogin': 'Email or password is wrong.',
    'errForbidden': "This account can't do that.",
    'errNotFound': 'That item is no longer available.',
    'errRateLimit': 'Too many tries just now. Please wait a minute and try again.',
    'errServer': 'Sravanam has a problem right now. Please try again in a little while.',
    'errGeneric': 'Something went wrong. Please try again.',
    'errTryAgain': 'Please try again in a moment.',
    'errCheckFields': 'Please check what you typed and try again.',
    'errBreached': 'This password has leaked on other sites. Please pick a different one.',
    'errPasswordLong': 'That password is too long. Use at most 128 characters.',
    'errInvalidCode': 'That code is wrong or too old. Ask for a new one.',
    'errWrongPassword': 'Your current password is not right.',
    'errSameEmail': 'That is already your email address.',
    'errEmailTaken': 'That email already has an account. Try signing in.',
    'errSignupClosed': 'New accounts are closed right now. Please ask Bunny.',
    'errPending': 'Your account is waiting for approval. Please ask Bunny.',
    'errVerifyEmail': 'Please confirm your email address first.',
    // ---- forgot password
    'forgotPassword': 'Forgot password?',
    'forgotTitle': 'Reset your password',
    'forgotLede': 'Type your email. We will send you a link to set a new password.',
    'forgotSend': 'Send link',
    'forgotSent': 'Check your email for a link.',
    'forgotSentBody': 'Open the link on this phone or any computer to set a new password, then sign in here.',
    'backToSignIn': 'Back to sign in',
    // ---- verify email
    'verifyTitle': 'Confirm your email',
    'verifySent': 'We sent a 6-digit code to {email}',
    'verifyCode': '6-digit code',
    'verifyConfirm': 'Confirm',
    'verifyResend': 'Send again',
    'verifyResendIn': 'Send again in {n} s',
    'verifyResent': 'A new code is on its way.',
    'verifyDone': 'Email confirmed. Thank you.',
    'verifyLater': 'Later',
    'verifyBanner': 'Please confirm your email address.',
    // ---- account
    'accountTitle': 'Account',
    'phonesSignedIn': 'Phones signed in',
    'thisPhone': 'This phone',
    'lastUsed': 'Last used {when}',
    'signOutPhone': 'Sign out',
    'signOutPhoneTitle': 'Sign out {device}?',
    'signOutPhoneBody': 'That phone will need the password to sign in again.',
    'signOutPhoneDone': 'Signed out.',
    'signOutAll': 'Sign out on all phones',
    'signOutAllBody': 'Every phone, this one too, will need the password to sign in again.',
    'changePassword': 'Change password',
    'currentPassword': 'Current password',
    'newPassword': 'New password',
    'showPassword': 'Show password',
    'hidePassword': 'Hide password',
    'savePassword': 'Save new password',
    'passwordChanged': 'Password changed. Other phones were signed out.',
    'loadFailed': "Couldn't load this. Pull down to try again.",
    'unknownDevice': 'Unknown phone',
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
    'freeNote': 'ఆడియో బహిరంగంగా లభ్యమయ్యే ప్రవచనాల నుండి; మూల లింకులు తెరిచే ఉంటాయి.',    'errNetwork': 'శ్రవణంను చేరలేకపోతున్నాం. ఇంటర్నెట్ చూసి మళ్ళీ ప్రయత్నించండి.',
    'errSessionEnded': 'ఈ ఫోన్‌లో మీరు సైన్ అవుట్ అయ్యారు. దయచేసి మళ్ళీ సైన్ ఇన్ చేయండి.',
    'errBadLogin': 'ఇమెయిల్ లేదా పాస్‌వర్డ్ తప్పు.',
    'errForbidden': 'ఈ ఖాతాతో అది చేయలేరు.',
    'errNotFound': 'అది ఇప్పుడు అందుబాటులో లేదు.',
    'errRateLimit': 'ఇప్పుడే చాలా ప్రయత్నాలు జరిగాయి. ఒక నిమిషం ఆగి మళ్ళీ ప్రయత్నించండి.',
    'errServer': 'శ్రవణంలో ఇప్పుడు సమస్య ఉంది. కాసేపట్లో మళ్ళీ ప్రయత్నించండి.',
    'errGeneric': 'ఏదో తప్పు జరిగింది. మళ్ళీ ప్రయత్నించండి.',
    'errTryAgain': 'కాసేపట్లో మళ్ళీ ప్రయత్నించండి.',
    'errCheckFields': 'మీరు టైప్ చేసింది ఒకసారి చూసి మళ్ళీ ప్రయత్నించండి.',
    'errBreached': 'ఈ పాస్‌వర్డ్ ఇతర సైట్లలో బయటపడింది. దయచేసి వేరేది ఎంచుకోండి.',
    'errPasswordLong': 'పాస్‌వర్డ్ చాలా పొడవుగా ఉంది. 128 అక్షరాల లోపు వాడండి.',
    'errInvalidCode': 'ఆ కోడ్ తప్పు లేదా పాతది. కొత్తది అడగండి.',
    'errWrongPassword': 'మీ ప్రస్తుత పాస్‌వర్డ్ సరిగ్గా లేదు.',
    'errSameEmail': 'అది ఇప్పటికే మీ ఇమెయిల్.',
    'errEmailTaken': 'ఈ ఇమెయిల్‌కు ఇప్పటికే ఖాతా ఉంది. సైన్ ఇన్ చేయండి.',
    'errSignupClosed': 'ప్రస్తుతం కొత్త ఖాతాలు తెరవడం లేదు. దయచేసి బన్నీని అడగండి.',
    'errPending': 'మీ ఖాతా ఆమోదం కోసం వేచి ఉంది. దయచేసి బన్నీని అడగండి.',
    'errVerifyEmail': 'ముందుగా మీ ఇమెయిల్‌ను నిర్ధారించండి.',
    'forgotPassword': 'పాస్‌వర్డ్ మర్చిపోయారా?',
    'forgotTitle': 'పాస్‌వర్డ్ మార్చండి',
    'forgotLede': 'మీ ఇమెయిల్ టైప్ చేయండి. కొత్త పాస్‌వర్డ్ పెట్టడానికి లింక్ పంపుతాం.',
    'forgotSend': 'లింక్ పంపండి',
    'forgotSent': 'లింక్ కోసం మీ ఇమెయిల్ చూడండి.',
    'forgotSentBody': 'ఆ లింక్‌ను ఈ ఫోన్‌లో లేదా ఏ కంప్యూటర్‌లోనైనా తెరిచి కొత్త పాస్‌వర్డ్ పెట్టండి, తర్వాత ఇక్కడ సైన్ ఇన్ చేయండి.',
    'backToSignIn': 'సైన్ ఇన్‌కు వెనక్కి',
    'verifyTitle': 'మీ ఇమెయిల్ నిర్ధారించండి',
    'verifySent': '{email} కు 6 అంకెల కోడ్ పంపాం',
    'verifyCode': '6 అంకెల కోడ్',
    'verifyConfirm': 'నిర్ధారించండి',
    'verifyResend': 'మళ్ళీ పంపండి',
    'verifyResendIn': '{n} సె. తర్వాత మళ్ళీ పంపండి',
    'verifyResent': 'కొత్త కోడ్ వస్తోంది.',
    'verifyDone': 'ఇమెయిల్ నిర్ధారించబడింది. ధన్యవాదాలు.',
    'verifyLater': 'తర్వాత',
    'verifyBanner': 'దయచేసి మీ ఇమెయిల్‌ను నిర్ధారించండి.',
    'accountTitle': 'ఖాతా',
    'phonesSignedIn': 'సైన్ ఇన్ అయిన ఫోన్లు',
    'thisPhone': 'ఈ ఫోన్',
    'lastUsed': 'చివరిగా వాడింది {when}',
    'signOutPhone': 'సైన్ అవుట్',
    'signOutPhoneTitle': '{device} ను సైన్ అవుట్ చేయాలా?',
    'signOutPhoneBody': 'ఆ ఫోన్‌లో మళ్ళీ సైన్ ఇన్ చేయడానికి పాస్‌వర్డ్ కావాలి.',
    'signOutPhoneDone': 'సైన్ అవుట్ అయింది.',
    'signOutAll': 'అన్ని ఫోన్లలో సైన్ అవుట్',
    'signOutAllBody': 'ఈ ఫోన్‌తో సహా ప్రతి ఫోన్‌లో మళ్ళీ సైన్ ఇన్ చేయడానికి పాస్‌వర్డ్ కావాలి.',
    'changePassword': 'పాస్‌వర్డ్ మార్చండి',
    'currentPassword': 'ప్రస్తుత పాస్‌వర్డ్',
    'newPassword': 'కొత్త పాస్‌వర్డ్',
    'showPassword': 'పాస్‌వర్డ్ చూపించు',
    'hidePassword': 'పాస్‌వర్డ్ దాచు',
    'savePassword': 'కొత్త పాస్‌వర్డ్ సేవ్ చేయండి',
    'passwordChanged': 'పాస్‌వర్డ్ మారింది. ఇతర ఫోన్లు సైన్ అవుట్ అయ్యాయి.',
    'loadFailed': 'ఇది తెరవలేకపోయాం. కిందికి లాగి మళ్ళీ ప్రయత్నించండి.',
    'unknownDevice': 'తెలియని ఫోన్',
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

/// The one sentence a person sees for an [ApiException]; the raw reason stays
/// in diagnostics.
extension ApiExceptionText on ApiException {
  String friendlyIn(S s) => s(messageKey);

  /// English, for places without a language at hand.
  String get friendly => friendlyIn(const S(Lang.en));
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
