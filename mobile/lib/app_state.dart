import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'config.dart';
import 'downloads.dart';
import 'models.dart';
import 'player.dart';
import 'strings.dart';

enum Phase { booting, signedOut, signedIn }

/// Everything the screens read: session, catalogue cache, resume positions,
/// downloads, and the player.
///
/// Deliberately a single `ChangeNotifier` rather than a dependency-injection
/// graph — one app, one user, one queue. Screens rebuild from [AppScope].
class AppState extends ChangeNotifier {
  AppState({String? baseUrl}) {
    api = Api(baseUrl: baseUrl);
    playback = PlaybackService(
      api: api,
      downloads: downloads,
      onSaveProgress: _saveProgress,
      onFinished: _finishItem,
    );
    playback.addListener(notifyListeners);
    downloads.addListener(notifyListeners);
  }

  static const String _kToken = 'auth.token';
  static const String _kUser = 'auth.user';
  static const String _kBase = 'pref.baseUrl';
  static const String _kTheme = 'pref.theme';
  static const String _kLang = 'pref.lang';

  late final Api api;
  final DownloadStore downloads = DownloadStore();
  late final PlaybackService playback;

  SharedPreferences? _prefs;

  Phase phase = Phase.booting;
  User? user;
  String baseUrl = Config.fallbackBaseUrl;
  ThemeMode themeMode = ThemeMode.dark;
  Lang lang = Lang.en;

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

  double positionOf(int itemId) {
    final local = _positions[itemId];
    if (local != null) return local;
    for (final r in resume) {
      if (r.itemId == itemId) return r.positionS;
    }
    return 0;
  }

  // -------------------------------------------------------------- lifecycle

  Future<void> boot() async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;

    baseUrl = Config.normaliseBase(prefs.getString(_kBase) ?? Config.fallbackBaseUrl);
    api.baseUrl = baseUrl;
    themeMode = _themeFrom(prefs.getString(_kTheme));
    lang = prefs.getString(_kLang) == 'te' ? Lang.te : Lang.en;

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

  List<Series> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return series;
    return series
        .where(
          (s) =>
              s.title.toLowerCase().contains(q) ||
              s.speaker.toLowerCase().contains(q) ||
              s.category.toLowerCase().contains(q),
        )
        .toList();
  }

  Series? seriesOf(int id) {
    for (final s in series) {
      if (s.id == id) return s;
    }
    return _details[id]?.series;
  }

  // --------------------------------------------------------------- progress

  Future<void> _saveProgress(int itemId, double positionS) async {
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
                ? Resume(
                    itemId: r.itemId,
                    positionS: positionS,
                    updatedAt: DateTime.now(),
                    item: r.item,
                    seriesTitle: r.seriesTitle,
                  )
                : r,
          )
          .toList();
    }
    try {
      await api.putProgress(itemId, positionS);
    } on ApiException {
      // Offline listening is legitimate: the position stays local and the next
      // successful save carries it back.
    }
  }

  Future<void> _finishItem(int itemId) async {
    _positions.remove(itemId);
    resume = resume.where((r) => r.itemId != itemId).toList();
    notifyListeners();
    try {
      await api.clearProgress(itemId);
    } on ApiException {
      // Same reasoning as above.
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

  Future<void> setBaseUrl(String raw) async {
    final next = Config.normaliseBase(raw);
    baseUrl = next;
    api.baseUrl = next;
    _details.clear();
    notifyListeners();
    await _prefs?.setString(_kBase, next);
    if (signedIn) await loadLibrary();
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
