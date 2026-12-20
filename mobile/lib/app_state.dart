import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'config.dart';
import 'device_name.dart';
import 'download_notifications.dart';
import 'downloads.dart';
import 'library_view.dart';
import 'models.dart';
import 'notices.dart';
import 'player.dart';
import 'strings.dart';
import 'telugu_titles.dart';
import 'token_store.dart';

enum Phase { booting, signedOut, signedIn }

/// Everything the screens read: session, catalogue cache, resume positions,
/// downloads, and the player.
///
/// Deliberately a single `ChangeNotifier` rather than a dependency-injection
/// graph — one app, one user, one queue. Screens rebuild from [AppScope].
class AppState extends ChangeNotifier {
  AppState({TokenStore? store, Api? api, Future<String> Function()? deviceName})
    : store = store ?? SecureTokenStore(),
      api = api ?? Api(),
      _deviceName = deviceName ?? readDeviceName {
    this.api
      ..persistTokens = _persistPair
      ..onSessionEnded = _sessionEnded
      ..lang = _langCode(lang);
    playback = PlaybackService(
      api: this.api,
      downloads: downloads,
      onSaveProgress: _saveProgress,
      onFinished: _finishItem,
      onNotice: _playbackNotice,
      langOf: () => lang,
    );
    playback.addListener(notifyListeners);
    downloads.addListener(notifyListeners);
    // Owned here, next to the store, so a download started from any screen
    // shows in the shade.
    _downloadNotifier = DownloadNotifier(downloads, langOf: () => lang)..start();
  }

  late final DownloadNotifier _downloadNotifier;

  /// v1.8.9 kept the token and the account JSON here, in plain
  /// SharedPreferences. Read once to carry the user over, then deleted.
  static const String _kLegacyToken = 'auth.token';
  static const String _kLegacyUser = 'auth.user';
  static const String _kTheme = 'pref.theme';
  static const String _kLang = 'pref.lang';
  static const String _kLibSort = 'pref.libsort';
  static const String _kQueue = 'queue.snapshot';

  final Api api;

  /// Tokens and the cached account. Never SharedPreferences.
  final TokenStore store;

  final Future<String> Function() _deviceName;
  final DownloadStore downloads = DownloadStore();
  late final PlaybackService playback;

  SharedPreferences? _prefs;

  Phase phase = Phase.booting;
  User? user;

  /// Why this phone was signed out without being asked (strings.dart key),
  /// shown once on the sign-in screen. Null after a deliberate sign-out.
  String? signedOutReason;

  /// The single production host. Not settable: the app talks to one server.
  String get baseUrl => Config.apiBase;
  ThemeMode themeMode = ThemeMode.dark;
  Lang lang = Lang.en;

  /// Library ordering, remembered across launches. Traditional by default.
  LibrarySort librarySort = LibrarySort.traditional;

  List<Series> series = const [];
  List<Resume> resume = const [];

  /// Home's Continue rail, straight from `GET /progress/continue`: one row per
  /// series — the resume point, or the next chapter when the last one finished.
  List<Resume> continueRows = const [];

  /// Every book in the catalogue, in series order.
  List<Book> books = const [];

  /// The kanda/parva an item belongs to, or null for a bookless series.
  Book? bookOf(Item item) {
    final id = item.bookId;
    if (id == null) return null;
    for (final b in books) {
      if (b.id == id) return b;
    }
    return null;
  }
  List<MyRequest> requests = const [];
  final Map<int, SeriesDetail> _details = {};

  bool loadingLibrary = false;
  String? libraryError;
  bool submittingRequest = false;

  /// Local, optimistic positions so the UI updates before the server answers.
  final Map<int, double> _positions = {};

  bool get signedIn => phase == Phase.signedIn && api.token != null;

  SeriesDetail? detailOf(int seriesId) => _details[seriesId];

  /// Where to resume `itemId`, or 0 if it has not been started — or has already
  /// been finished, in which case starting there would play silence.
  double positionOf(int itemId) {
    final local = _positions[itemId];
    if (local != null) return local;
    for (final r in resume) {
      if (r.itemId == itemId) return r.finished ? 0 : r.positionS;
    }
    return 0;
  }

  // -------------------------------------------------------------- lifecycle

  /// Writes the queue's shape (series, chapter, position) so a relaunch can put the
  /// listener back mid-discourse instead of at the shelf. Cheap: a few strings.
  Future<void> _persistQueueSnapshot() async {
    final prefs = _prefs;
    final s = playback.series;
    final item = playback.current;
    if (prefs == null || s == null || item == null) return;
    final positionS = positionOf(item.id);
    await prefs.setString(
      _kQueue,
      jsonEncode({
        'series_id': s.id,
        'item_id': item.id,
        'index': playback.index,
        'position_s': positionS,
        'at': DateTime.now().toIso8601String(),
      }),
    );
  }

  /// Restores the last queue into the player, loaded but paused.
  ///
  /// NOT run automatically at boot any more: loading a queue on launch could
  /// write the snapshot's old position over newer listening. The snapshot is
  /// still recorded, so this is available for a future "Resume last session" tap.
  Future<void> restoreLastQueue() async {
    final raw = _prefs?.getString(_kQueue);
    if (raw == null || raw.isEmpty) return;
    try {
      final j = jsonDecodeMap(raw);
      final seriesId = (j['series_id'] as num?)?.toInt();
      final index = (j['index'] as num?)?.toInt() ?? 0;
      final positionS = (j['position_s'] as num?)?.toDouble() ?? 0;
      if (seriesId == null) return;
      // Older than a week is stale enough to ignore.
      final at = DateTime.tryParse((j['at'] as String?) ?? '');
      if (at != null && DateTime.now().difference(at).inDays > 7) return;

      final detail = detailOf(seriesId) ?? await loadSeries(seriesId);
      if (detail.items.isEmpty) return;
      await playback.openSeries(
        series: detail.series,
        items: detail.items,
        index: index,
        startAt: positionS,
        autoplay: false,
      );
    } on Object {
      // Nothing to restore, or nothing to restore it from.
    }
  }

  Future<void> boot() async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;

    themeMode = _themeFrom(prefs.getString(_kTheme));
    lang = prefs.getString(_kLang) == 'te' ? Lang.te : Lang.en;
    api.lang = _langCode(lang);
    librarySort = _sortFrom(prefs.getString(_kLibSort));

    try {
      await downloads.load();
    } on Object {
      // No storage directory (tests, a broken mount): the list stays empty and
      // the app still opens.
    }

    api.deviceName = await _deviceName();

    if (await _restoreSession(prefs)) {
      phase = Phase.signedIn;
      notifyListeners();
      // A stale token must not look like a signed-in session for longer than
      // one round trip; but a cold-start network hiccup must not sign anyone out.
      try {
        await _upgradeLegacy(prefs);
        user = await api.me();
        await persistUser();
        // A language change that never reached the server (offline, app
        // killed) is retried here, once per launch.
        if (user?.lang != _langCode(lang)) unawaited(_pushLang());
        await loadLibrary();
      } on ApiException catch (e) {
        if (e.unauthorized) {
          await signOut(reason: 'errSessionEnded');
        } else {
          libraryError = e.friendlyIn(S(lang));
        }
      }
    } else {
      phase = Phase.signedOut;
    }
    notifyListeners();
  }

  /// Puts the stored session back into [api]. True if there is one.
  Future<bool> _restoreSession(SharedPreferences prefs) async {
    final access = await store.read(SecureKeys.access);
    final refresh = await store.read(SecureKeys.refresh);
    final expMs = int.tryParse(await store.read(SecureKeys.accessExp) ?? '');
    if (access != null && access.isNotEmpty && refresh != null && refresh.isNotEmpty) {
      api.restorePair(TokenPair(
        access: access,
        refresh: refresh,
        accessExpiresAt: expMs == null || expMs == 0
            ? null
            : DateTime.fromMillisecondsSinceEpoch(expMs),
      ));
      user = _decodeUser(await store.read(SecureKeys.user));
      return true;
    }
    final legacy = (access != null && access.isNotEmpty) ? access : prefs.getString(_kLegacyToken);
    if (legacy == null || legacy.isEmpty) return false;
    api.token = legacy;
    user = _decodeUser(await store.read(SecureKeys.user) ?? prefs.getString(_kLegacyUser));
    return true;
  }

  /// v1.8.9 → v1.9.0 with zero taps: swap the legacy 7-day token for an app2
  /// pair, store the pair in secure storage, and only then delete the legacy
  /// copy from SharedPreferences.
  ///
  /// Any failure except "that token is dead" leaves everything as it was: the
  /// legacy token keeps working in memory and the next launch tries again.
  /// Nobody is signed out for being offline on the day they update.
  Future<void> _upgradeLegacy(SharedPreferences prefs) async {
    final legacy = api.token;
    if (legacy == null || !api.isLegacy) return;
    try {
      await api.upgradeLegacy(legacy);
    } on ApiException catch (e) {
      // 401: expired or revoked — v1.8.9 would have signed out here too, and
      // the caller does exactly that.
      if (e.unauthorized) rethrow;
      return;
    }
    await persistUser();
    await prefs.remove(_kLegacyToken);
    await prefs.remove(_kLegacyUser);
  }

  /// Refresh order matters: the refresh token first, so a crash between writes
  /// never leaves only the burnt one on disk.
  Future<void> _persistPair(TokenPair pair) async {
    final refresh = pair.refresh;
    if (refresh != null) {
      await store.write(SecureKeys.refresh, refresh);
    } else {
      await store.delete(SecureKeys.refresh);
    }
    await store.write(SecureKeys.access, pair.access);
    await store.write(
      SecureKeys.accessExp,
      '${pair.accessExpiresAt?.millisecondsSinceEpoch ?? 0}',
    );
  }

  /// The server refused the refresh token: signed out elsewhere, password
  /// reset, or a copied token was replayed. Sign out cleanly and say so.
  void _sessionEnded() {
    if (phase != Phase.signedIn) return;
    unawaited(signOut(reason: 'errSessionEnded'));
  }

  Future<void> signIn({required String email, required String password}) async {
    final result = await api.login(email: email, password: password);
    await _adopt(result.user);
  }

  Future<void> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final result = await api.register(name: name, email: email, password: password);
    await _adopt(result.user);
    verifyCodeSent = true;
  }

  /// The api has already persisted and adopted the token pair.
  Future<void> _adopt(User signedInUser) async {
    user = signedInUser;
    phase = Phase.signedIn;
    signedOutReason = null;
    libraryError = null;
    _verifyGate = false;
    verifyPromptShown = false;
    verifyCodeSent = false;
    await persistUser();
    notifyListeners();
    await loadLibrary();
    // Sign-in responses do not say whether the address is confirmed.
    await refreshAccount();
  }

  // --------------------------------------------------------------- account

  /// Set when the server answered `verify_email`, or `/auth/me` says the
  /// address is unconfirmed. Never blocks playback by itself.
  bool _verifyGate = false;

  bool get needsVerification => user?.emailVerified == false || _verifyGate;

  /// The verification screen opens by itself once per launch, not on every
  /// rebuild; after "Later" the banner stays.
  bool verifyPromptShown = false;

  /// A code already went out this session (sign-up mails one; so does the
  /// screen). Opening the screen again must not send another: each new code
  /// voids the last, and the one in the mailbox would stop working.
  bool verifyCodeSent = false;

  /// Re-reads `/auth/me` (verification state, name, email). Quiet on failure.
  Future<void> refreshAccount() async {
    try {
      user = await api.me();
      await persistUser();
      notifyListeners();
    } on ApiException catch (e) {
      _noteVerification(e);
    }
  }

  void _noteVerification(ApiException e) {
    if (!e.needsVerification || _verifyGate) return;
    _verifyGate = true;
    notifyListeners();
  }

  Future<void> markVerified() async {
    _verifyGate = false;
    user = user?.copyWith(emailVerified: true);
    await persistUser();
    notifyListeners();
  }

  /// Every phone, this one included.
  Future<void> signOutEverywhere() async {
    await api.logoutAll();
    await signOut();
  }

  Future<void> changePassword({required String current, required String next}) async {
    final freshLegacy = await api.changePassword(current: current, next: next);
    if (freshLegacy != null && api.isLegacy) {
      // Not upgraded yet (offline at first launch): keep the replacement where
      // the upgrade will look for it.
      api.token = freshLegacy;
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      await prefs.setString(_kLegacyToken, freshLegacy);
    }
  }

  /// Removes the account on the server, then clears the local session. Play
  /// Store policy: available inside the app, and it must actually delete.
  Future<void> deleteAccount() async {
    await api.deleteAccount();
    await signOut();
  }

  /// [reason] is a strings.dart key for the sign-in screen when the sign-out
  /// was not the listener's own choice.
  Future<void> signOut({String? reason}) async {
    await playback.stop();
    api.clearSession();
    user = null;
    phase = Phase.signedOut;
    signedOutReason = reason;
    _verifyGate = false;
    verifyPromptShown = false;
    verifyCodeSent = false;
    series = const [];
    resume = const [];
    continueRows = const [];
    books = const [];
    requests = const [];
    _details.clear();
    _positions.clear();
    for (final k in SecureKeys.all) {
      await store.delete(k);
    }
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.remove(_kLegacyToken);
    await prefs.remove(_kLegacyUser);
    notifyListeners();
  }

  /// The account JSON goes to secure storage (it holds the email), encoded with
  /// jsonEncode — a name with a quote or a backslash broke the old hand-built
  /// string.
  Future<void> persistUser() async {
    final u = user;
    if (u == null) return;
    await store.write(SecureKeys.user, jsonEncode(u.toJson()));
  }

  static User? _decodeUser(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return User.fromJson(jsonDecodeMap(raw));
    } on Object {
      return null;
    }
  }

  // ---------------------------------------------------------------- library

  Future<void> loadLibrary() async {
    if (api.token == null) return;
    loadingLibrary = true;
    libraryError = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        api.series(),
        api.resume(),
        api.resumeContinue(),
        api.myRequests(),
        api.books(),
      ]);
      series = results[0] as List<Series>;
      resume = results[1] as List<Resume>;
      continueRows = results[2] as List<Resume>;
      requests = results[3] as List<MyRequest>;
      books = results[4] as List<Book>;
      _positions.clear();
      for (final r in resume) {
        _positions[r.itemId] = r.positionS;
      }
    } on ApiException catch (e) {
      if (e.unauthorized) {
        await signOut(reason: 'errSessionEnded');
        return;
      }
      _noteVerification(e);
      libraryError = e.friendlyIn(S(lang));
    } finally {
      loadingLibrary = false;
      notifyListeners();
    }
  }

  /// Series detail, cached for the session. The list endpoint embeds counts but
  /// not items, so a series costs exactly one request the first time.
  Future<SeriesDetail> loadSeries(int seriesId, {bool force = false}) async {
    final cached = _details[seriesId];
    if (cached != null && !force) return cached;
    final detail = await api.seriesDetail(seriesId);
    _details[seriesId] = detail;
    // Keep the list row's cover/counts fresh if the catalogue changed.
    final i = series.indexWhere((s) => s.id == seriesId);
    if (i >= 0) {
      final updated = [...series];
      updated[i] = detail.series;
      series = updated;
    }
    notifyListeners();
    return detail;
  }

  Series? seriesOf(int id) {
    for (final s in series) {
      if (s.id == id) return s;
    }
    return _details[id]?.series;
  }

  /// Player notices, in the listener's language. The service has no context and
  /// no strings; it names the moment, this formats it.
  void _playbackNotice(String key, String? arg) {
    final s = S(lang);
    // The only argument the service sends is an episode title.
    final text = arg == null ? s.call(key) : '${s.call(key)}: ${itemTitle(arg, lang)}';
    showNotice(text);
  }

  // --------------------------------------------------------------- progress

  Future<void> _saveProgress(int itemId, double positionS, [bool rewind = false]) async {
    // Never let a stale local write pull the shown position backwards: the UI
    // reads these numbers and a jump backwards looks like lost listening.
    final known = _positions[itemId];
    if (!rewind && known != null && positionS < known - 60) return;
    _positions[itemId] = positionS;
    final existing = resume.where((r) => r.itemId == itemId).toList();
    final detail = _detailForItem(itemId);
    if (detail != null && existing.isEmpty) {
      // Add a resume row locally so Home updates without a refetch.
      resume = [
        Resume(
          itemId: itemId,
          positionS: positionS,
          updatedAt: DateTime.now(),
          item: detail.item,
          seriesTitle: detail.series.title,
        ),
        ...resume,
      ];
      notifyListeners();
    } else if (existing.isNotEmpty) {
      resume = resume
          .map(
            (r) => r.itemId == itemId
                ? r.copyWith(positionS: positionS, finishedFlag: false)
                : r,
          )
          .toList();
    }
    unawaited(_persistQueueSnapshot());
    try {
      await api.putProgress(itemId, positionS, rewind: rewind);
    } on ApiException {
      // Offline listening is legitimate: the position stays local and the next
      // successful save carries it back.
    }
  }

  /// A finished chapter keeps its row and gets the server's `finished` flag —
  /// deleting the row is what used to make a chapter look unheard, then silent.
  Future<void> _finishItem(int itemId) async {
    final detail = _detailForItem(itemId);
    final existing = resume.where((r) => r.itemId == itemId).firstOrNull;
    final durationS = existing?.item.durationS ?? detail?.item.durationS ?? 0;
    final positionS = existing?.positionS ?? durationS;
    final item = existing?.item ?? detail?.item;

    _positions.remove(itemId);
    if (item != null) {
      final marked = Resume(
        itemId: itemId,
        positionS: positionS <= 0 ? durationS : positionS,
        updatedAt: DateTime.now(),
        item: item,
        seriesTitle: existing?.seriesTitle ?? detail?.series.title ?? '',
        finishedFlag: true,
      );
      resume = [marked, ...resume.where((r) => r.itemId != itemId)];
    }
    notifyListeners();
    try {
      // The server would derive this from the position too; sending the flag
      // makes the intent explicit.
      await api.putProgress(itemId, positionS, finished: true);
    } on ApiException {
      // Offline listening is legitimate; the next save carries it back.
    }
  }

  /// A chapter marked listened, or un-marked by pressing the same tick again.
  ///
  /// Un-marking CLEARS the row instead of writing `finished: false`: the server
  /// derives the flag from the position, so a row left at the end would read as
  /// finished again on the very next fetch.
  Future<void> toggleListened(int itemId) async {
    final existing = resume.where((r) => r.itemId == itemId).firstOrNull;
    final detail = _detailForItem(itemId);
    final item = existing?.item ?? detail?.item;
    if (item == null) return;

    final durationS = existing?.item.durationS ?? detail?.item.durationS ?? 0;
    final seriesTitle = existing?.seriesTitle ?? detail?.series.title ?? '';

    if (existing?.finished ?? false) {
      resume = resume.where((r) => r.itemId != itemId).toList();
      _positions.remove(itemId);
      notifyListeners();
      try {
        await api.clearProgress(itemId);
      } on ApiException {
        // Offline: the row comes back with the next successful load. Better a
        // late un-mark than a failure that loses the tap.
      }
      return;
    }

    _positions[itemId] = durationS;
    resume = [
      Resume(
        itemId: itemId,
        positionS: durationS,
        updatedAt: DateTime.now(),
        item: item,
        seriesTitle: seriesTitle,
        finishedFlag: true,
      ),
      ...resume.where((r) => r.itemId != itemId),
    ];
    notifyListeners();
    try {
      await api.putProgress(itemId, durationS, finished: true);
    } on ApiException {
      // Same bargain as above.
    }
  }

  /// Whether this chapter is currently marked listened.
  bool isListened(int itemId) =>
      resume.any((r) => r.itemId == itemId && r.finished);

  ({Item item, Series series})? _detailForItem(int itemId) {
    for (final detail in _details.values) {
      for (final item in detail.items) {
        if (item.id == itemId) return (item: item, series: detail.series);
      }
    }
    for (final r in resume) {
      if (r.itemId == itemId) {
        final s = seriesOf(r.item.seriesId);
        if (s != null) return (item: r.item, series: s);
      }
    }
    return null;
  }

  // --------------------------------------------------------------- requests

  Future<void> submitRequest({required String title, String? notes}) async {
    submittingRequest = true;
    notifyListeners();
    try {
      final created = await api.createRequest(title: title, notes: notes);
      requests = [created, ...requests];
    } finally {
      submittingRequest = false;
      notifyListeners();
    }
  }

  Future<void> refreshRequests() async {
    try {
      requests = await api.myRequests();
      notifyListeners();
    } on ApiException {
      // Nothing to do: the list simply stays as it was.
    }
  }

  // -------------------------------------------------------------- settings

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    await _prefs?.setString(_kTheme, _themeName(mode));
  }

  Future<void> setLang(Lang value) async {
    lang = value;
    api.lang = _langCode(value);
    notifyListeners();
    // The notifier listens to the store, not to us, so tell it directly.
    _downloadNotifier.refresh();
    await _prefs?.setString(_kLang, _langCode(value));
    // Mails follow the app's language. Fire-and-forget: the switch is already
    // done on this phone; a failure is retried at the next launch (boot) and
    // healed by the next sign-in, which carries the language too.
    if (signedIn) unawaited(_pushLang());
  }

  static String _langCode(Lang value) => value == Lang.te ? 'te' : 'en';

  /// Never throws and never signs anyone out: the language is a preference,
  /// not a reason to lose the session.
  Future<void> _pushLang() async {
    final code = _langCode(lang);
    try {
      await api.setLang(code);
      user = user?.copyWith(lang: code);
      await persistUser();
    } on Object catch (e) {
      api.lastError = 'Could not save the language on the server: $e';
    }
  }

  Future<void> setLibrarySort(LibrarySort value) async {
    librarySort = value;
    notifyListeners();
    await _prefs?.setString(_kLibSort, value.name);
  }

  static LibrarySort _sortFrom(String? raw) {
    for (final s in LibrarySort.values) {
      if (s.name == raw) return s;
    }
    return LibrarySort.traditional;
  }

  static ThemeMode _themeFrom(String? raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      default:
        return ThemeMode.dark;
    }
  }

  static String _themeName(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.system:
        return 'system';
      case ThemeMode.dark:
        return 'dark';
    }
  }

  @override
  void dispose() {
    _downloadNotifier.stop();
    playback.dispose();
    downloads.dispose();
    super.dispose();
  }
}

Map<String, dynamic> jsonDecodeMap(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is Map<String, dynamic>) return decoded;
  return <String, dynamic>{};
}
