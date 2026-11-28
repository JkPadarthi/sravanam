import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'config.dart';
import 'downloads.dart';
import 'library_view.dart';
import 'models.dart';
import 'notices.dart';
import 'player.dart';
import 'strings.dart';

enum Phase { booting, signedOut, signedIn }

/// Everything the screens read: session, catalogue cache, resume positions,
/// downloads, and the player.
///
/// Deliberately a single `ChangeNotifier` rather than a dependency-injection
/// graph — one app, one user, one queue. Screens rebuild from [AppScope].
class AppState extends ChangeNotifier {
  AppState() {
    api = Api();
    playback = PlaybackService(
      api: api,
      downloads: downloads,
      onSaveProgress: _saveProgress,
      onFinished: _finishItem,
      onNotice: _playbackNotice,
      readyGate: () => backgroundReady,
    );
    playback.addListener(notifyListeners);
    downloads.addListener(notifyListeners);
  }

  final Completer<void> _bgGate = Completer<void>();

  /// Resolves when the media session has settled either way.
  Future<void> get backgroundReady => _bgGate.future;

  /// True when the lock screen / notification layer came up.
  bool backgroundSession = false;

  /// Whether the media session is wanted at all. OFF by default: with the
  /// session active just_audio_background owns the single AudioPlayer, and any
  /// second player (the Settings tone test) or a failed handshake leaves the app
  /// reporting "playing" with duration 0 and no audio. Playback comes first; the
  /// lock screen is opt-in until it is proven on a device.
  bool backgroundEnabled = false;

  /// Persists the choice. Takes effect at the next launch, because the media
  /// session must exist before the engine is created.
  Future<void> setBackgroundEnabled(bool value) async {
    backgroundEnabled = value;
    await _prefs?.setBool(_kBackground, value);
    notifyListeners();
  }

  /// Why it did not, for Settings → Playback diagnostics.
  String? backgroundError;

  /// Brings up the media session. One automatic retry, because the very first
  /// service bind after a cold install is often slower than the ceiling.
  Future<void> _initBackground({bool retry = false}) async {
    // A media session exists on phones only. Skipping elsewhere also keeps the
    // widget tests (which run on the host) from touching a platform service.
    if (!(Platform.isAndroid || Platform.isIOS)) {
      if (!_bgGate.isCompleted) _bgGate.complete();
      return;
    }
    try {
      await JustAudioBackground.init(
        androidNotificationChannelId: 'com.jkpadarthi.sravanam.playback',
        androidNotificationChannelName: 'Sravanam',
        androidNotificationOngoing: true,
        // Keeping the notification after pause means the listener can resume
        // from the lock screen instead of relaunching the app.
        androidStopForegroundOnPause: false,
      ).timeout(const Duration(seconds: 20));
      backgroundSession = true;
      backgroundError = null;
    } on Exception catch (e) {
      // TimeoutException is an Exception too, so one clause covers both a
      // refusal and a hang.
      backgroundSession = false;
      backgroundError = e is TimeoutException ? 'timed out after 20 s' : '$e';
      if (!retry) {
        await Future<void>.delayed(const Duration(seconds: 2));
        await _initBackground(retry: true);
        return;
      }
    }
    if (!_bgGate.isCompleted) _bgGate.complete();
    notifyListeners();
    await _askNotificationPermission();
  }

  /// Settings → "Retry lock screen": re-attempts the media session and reports
  /// the outcome. A player created before the session came up stays
  /// notification-less until the app restarts, so say so.
  Future<String> retryBackgroundSession() async {
    if (backgroundSession) return 'already active';
    await _initBackground(retry: true);
    if (backgroundSession) {
      return 'media session came up — restart the app once so the player joins it';
    }
    return backgroundError ?? 'failed';
  }

  /// Android 13+ hides the media notification unless POST_NOTIFICATIONS is
  /// granted; the foreground service still runs, the shade row does not appear.
  Future<void> _askNotificationPermission() async {
    if (!Platform.isAndroid) return;
    try {
      final status = await Permission.notification.status;
      if (status.isDenied && !status.isPermanentlyDenied) {
        await Permission.notification.request();
      }
    } on Exception catch (_) {
      // Denied is a valid answer; playback works without the notification.
    }
  }

  static const String _kToken = 'auth.token';
  static const String _kUser = 'auth.user';
  static const String _kTheme = 'pref.theme';
  static const String _kLang = 'pref.lang';
  static const String _kLibSort = 'pref.libsort';
  static const String _kQueue = 'queue.snapshot';
  static const String _kBackground = 'pref.background';

  late final Api api;
  final DownloadStore downloads = DownloadStore();
  late final PlaybackService playback;

  SharedPreferences? _prefs;

  Phase phase = Phase.booting;
  User? user;
  /// The single production host. Not settable: the app talks to one server.
  String get baseUrl => Config.apiBase;
  ThemeMode themeMode = ThemeMode.dark;
  Lang lang = Lang.en;

  /// Library ordering, remembered across launches. Traditional by default.
  LibrarySort librarySort = LibrarySort.traditional;

  List<Series> series = const [];
  List<Resume> resume = const [];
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
    librarySort = _sortFrom(prefs.getString(_kLibSort));
    backgroundEnabled = prefs.getBool(_kBackground) ?? false;
    if (backgroundEnabled) {
      unawaited(_initBackground());
    } else if (!_bgGate.isCompleted) {
      // Nothing waits on a session that was not asked for.
      _bgGate.complete();
    }

    await downloads.load();

    final token = prefs.getString(_kToken);
    final cachedUser = prefs.getString(_kUser);
    if (token != null && token.isNotEmpty) {
      api.token = token;
      if (cachedUser != null && cachedUser.isNotEmpty) {
        try {
          user = User.fromJson(jsonDecodeMap(cachedUser));
        } catch (_) {
          user = null;
        }
      }
      phase = Phase.signedIn;
      notifyListeners();
      // A stale token must not look like a signed-in session for longer than
      // one round trip; but a cold-start network hiccup must not sign anyone out.
      try {
        user = await api.me();
        await persistUser();
        await loadLibrary();
      } on ApiException catch (e) {
        if (e.unauthorized) {
          await signOut();
        } else {
          libraryError = e.friendly;
        }
      }
    } else {
      phase = Phase.signedOut;
    }
    notifyListeners();
  }

  Future<void> signIn({required String email, required String password}) async {
    final result = await api.login(email: email, password: password);
    await _adopt(result.token, result.user);
  }

  Future<void> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final result = await api.register(name: name, email: email, password: password);
    await _adopt(result.token, result.user);
  }

  Future<void> _adopt(String token, User signedInUser) async {
    api.token = token;
    user = signedInUser;
    phase = Phase.signedIn;
    libraryError = null;
    await _prefs?.setString(_kToken, token);
    await persistUser();
    notifyListeners();
    await loadLibrary();
  }

  /// Removes the account on the server, then clears the local session. Play
  /// Store policy: available inside the app, and it must actually delete.
  Future<void> deleteAccount() async {
    await api.deleteAccount();
    await signOut();
  }

  Future<void> signOut() async {
    await playback.stop();
    api.token = null;
    user = null;
    phase = Phase.signedOut;
    series = const [];
    resume = const [];
    requests = const [];
    _details.clear();
    _positions.clear();
    await _prefs?.remove(_kToken);
    await _prefs?.remove(_kUser);
    notifyListeners();
  }

  Future<void> persistUser() async {
    final u = user;
    if (u == null) return;
    await _prefs?.setString(
      _kUser,
      '{"id":${u.id},"name":"${u.name.replaceAll('"', r'\"')}",'
      '"email":"${u.email.replaceAll('"', r'\"')}","is_admin":${u.isAdmin}}',
    );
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
        api.myRequests(),
      ]);
      series = results[0] as List<Series>;
      resume = results[1] as List<Resume>;
      requests = results[2] as List<MyRequest>;
      _positions.clear();
      for (final r in resume) {
        _positions[r.itemId] = r.positionS;
      }
    } on ApiException catch (e) {
      if (e.unauthorized) {
        await signOut();
        return;
      }
      libraryError = e.friendly;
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
    final text = arg == null ? s.call(key) : '${s.call(key)}: $arg';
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
    notifyListeners();
    await _prefs?.setString(_kLang, value == Lang.te ? 'te' : 'en');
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
