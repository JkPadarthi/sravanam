import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'models.dart';

/// One chapter on its way down. Immutable, so the UI and the notification read
/// a consistent snapshot rather than fields that move under them mid-build.
@immutable
class ActiveDownload {
  const ActiveDownload({
    required this.itemId,
    required this.seriesId,
    required this.title,
    required this.seriesTitle,
    required this.receivedBytes,
    required this.totalBytes,
    required this.startedAt,
  });

  final int itemId;
  final int seriesId;
  final String title;
  final String seriesTitle;
  final int receivedBytes;

  /// 0 when neither the server nor the catalogue knows the size.
  final int totalBytes;
  final DateTime startedAt;

  /// 0..0.99, or null while the size is unknown. Capped below 1 because an
  /// active download is by definition unfinished: the last byte arrives before
  /// the flush and rename, and a full bar that then fails is a lie.
  double? get fraction =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 0.99) : null;

  ActiveDownload withReceived(int bytes, int total) => ActiveDownload(
    itemId: itemId,
    seriesId: seriesId,
    title: title,
    seriesTitle: seriesTitle,
    receivedBytes: bytes,
    totalBytes: total,
    startedAt: startedAt,
  );
}

/// Thrown by [DownloadStore.download] when the listener cancelled it, so callers
/// can stay quiet instead of reporting a failure nobody had.
class DownloadCancelled implements Exception {
  const DownloadCancelled();
}

/// The extension for a cover from its `content-type`. The archive mixes
/// formats, and a `.png` name on JPEG bytes is a lie some decoders refuse.
String coverExtFor(String? contentType) {
  final type = (contentType ?? '').split(';').first.trim().toLowerCase();
  switch (type) {
    case 'image/png':
      return 'png';
    case 'image/webp':
      return 'webp';
    default:
      return 'jpg';
  }
}

/// `key` is an art key from [Item.artKey] — `b21` for a kanda, `s28` for a series.
String coverFileName(String key, String? contentType) =>
    'cover_$key.${coverExtFor(contentType)}';

// Group 1 is the key; a bare number is a cover cached before art was per-book,
// which could only ever have been the series'.
final RegExp _coverName = RegExp(r'^cover_([sb]?\d+)\.(png|jpg|webp)$');

/// Offline audio, kept in app-private storage.
///
/// Never a shared Downloads folder: these files are the app's own cache, the
/// index lives in preferences, and deleting the app takes them with it.
class DownloadStore extends ChangeNotifier {
  /// [clientFactory] and [directory] exist for tests.
  DownloadStore({http.Client Function()? clientFactory, Directory? directory})
    : _newClient = clientFactory ?? http.Client.new,
      _dir = directory;

  final http.Client Function() _newClient;

  static const String _prefsKey = 'offline.index.v2';

  final Map<int, OfflineItem> _items = {};
  final Map<int, ActiveDownload> _active = {};

  /// Open connections, so a cancel can abort a stalled stream instead of
  /// waiting for a chunk that may never come.
  final Map<int, http.Client> _clients = {};
  final Set<int> _cancelled = {};

  /// seriesId -> cover file on disk. Built from the directory at load, so a
  /// cover fetched once is never fetched again.
  final Map<String, String> _covers = {};
  final Set<String> _coverFetching = {};

  /// A 170 MB file arrives in thousands of chunks; rebuilding the UI on each
  /// one is wasted frames. A few updates a second still looks live.
  static const Duration _notifyEvery = Duration(milliseconds: 250);
  Directory? _dir;

  /// Downloaded items, newest first.
  List<OfflineItem> get items {
    final list = _items.values.toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    return list;
  }

  int get count => _items.length;

  int get bytes {
    var total = 0;
    for (final i in _items.values) {
      total += i.bytes;
    }
    return total;
  }

  bool isDownloaded(int itemId) => _items.containsKey(itemId);

  bool isDownloading(int itemId) => _active.containsKey(itemId);

  /// 0..0.99, or null while the total size is unknown (or not downloading).
  double? progressOf(int itemId) => _active[itemId]?.fraction;

  /// Downloads in flight, oldest first, so rows do not jump around.
  List<ActiveDownload> get active {
    final list = _active.values.toList()
      ..sort((a, b) {
        final byTime = a.startedAt.compareTo(b.startedAt);
        return byTime != 0 ? byTime : a.itemId.compareTo(b.itemId);
      });
    return list;
  }

  /// Stops one chapter. The loop sees the flag; closing the client unblocks it
  /// if the network has stalled; its cleanup deletes the `.part` and the row.
  void cancel(int itemId) {
    if (!_active.containsKey(itemId)) return;
    _cancelled.add(itemId);
    _clients[itemId]?.close();
  }

  String? pathOf(int itemId) => _items[itemId]?.path;

  String? coverPathOf(String artKey) {
    final path = _covers[artKey];
    if (path == null || !File(path).existsSync()) return null;
    return path;
  }

  /// A `file://` URI, because Media3's bitmap loader cannot fetch the remote
  /// cover with the phone offline — which is when downloads matter.
  Uri? coverUriOf(String artKey) {
    final path = coverPathOf(artKey);
    return path == null ? null : Uri.file(path);
  }

  Future<void> load() async {
    final root = await getApplicationSupportDirectory();
    _dir = Directory('${root.path}/downloads');
    if (!await _dir!.exists()) {
      await _dir!.create(recursive: true);
    }

    _scanCovers(_dir!);

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final entry in decoded) {
        if (entry is! Map<String, dynamic>) continue;
        final item = OfflineItem.fromJson(entry);
        // Trust the file, not the index: a cleaned-up phone or a failed rename
        // must not leave a playable-looking row that throws on tap.
        if (File(item.path).existsSync()) {
          _items[item.itemId] = item;
        }
      }
    } on FormatException {
      // A corrupt index is not worth crashing over; the files are re-downloadable.
    }
    notifyListeners();
    unawaited(_fillMissingCovers());
  }

  void _scanCovers(Directory dir) {
    try {
      for (final f in dir.listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        final m = _coverName.firstMatch(name);
        if (m != null) {
          final raw = m.group(1)!;
          // `cover_28.png` predates books; it is series 28's art.
          _covers[raw.startsWith('b') || raw.startsWith('s') ? raw : 's$raw'] = f.path;
        } else if (name.startsWith('cover_') && name.endsWith('.part')) {
          // Left by a fetch the app was killed in the middle of.
          f.deleteSync();
        }
      }
    } on FileSystemException {
      // No covers is a cosmetic loss, not a reason to fail start-up.
    }
  }

  /// Chapters downloaded offline, or before covers were cached, get their art
  /// on the next launch with a connection. One at a time: this is background
  /// work and must not compete with playback for the network.
  Future<void> _fillMissingCovers() async {
    for (final i in _items.values) {
      final uri = i.bookCoverUri(Config.apiBase) ??
          Uri.parse('${Config.apiBase}/catalog/series/${i.seriesId}/cover');
      await _fetchCover(i.artKey, uri);
    }
  }

  /// Never throws: a missing cover costs a picture, never a chapter.
  Future<void> _fetchCover(String artKey, Uri? uri) async {
    if (uri == null || coverPathOf(artKey) != null) return;
    if (!_coverFetching.add(artKey)) return;
    final client = _newClient();
    File? partial;
    try {
      final dir = _dir ??= await _resolveDir();
      final response = await client
          .get(uri)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return;
      final name = coverFileName(artKey, response.headers['content-type']);
      final target = File('${dir.path}/$name');
      partial = File('${dir.path}/cover_$artKey.part');
      await partial.writeAsBytes(response.bodyBytes, flush: true);
      await partial.rename(target.path);
      partial = null;
      // The last chapter carrying this art may have been removed mid-flight.
      if (!_items.values.any((i) => i.artKey == artKey)) {
        await target.delete();
        return;
      }
      _covers[artKey] = target.path;
      notifyListeners();
    } on Object {
      // Offline, 404 for a series without art, a full disk: all just "no art".
    } finally {
      client.close();
      _coverFetching.remove(artKey);
      if (partial != null) {
        try {
          if (await partial.exists()) await partial.delete();
        } on Object {
          // Swept up by the next load.
        }
      }
    }
  }

  /// Covers belong to downloaded chapters; once a series has none, its cover
  /// is storage the listener can neither see nor clear.
  Future<void> _pruneCovers() async {
    final keep = {for (final i in _items.values) i.artKey};
    final stale = _covers.keys.where((id) => !keep.contains(id)).toList();
    for (final id in stale) {
      final f = File(_covers.remove(id)!);
      try {
        if (await f.exists()) await f.delete();
      } on FileSystemException {
        // A leftover cover is harmless and goes on the next prune.
      }
    }
  }

  /// [headers] is asked for at the moment the request goes out, not when the
  /// tap happened: with 15-minute access tokens, chapter 20 of a bulk sweep
  /// starts long after the token chapter 1 used has died. A 401 anyway (the
  /// token expired between the check and the request) gets one
  /// [onUnauthorized] — the api's single-flight refresh — and one retry.
  ///
  /// Once the server has answered 200 the file streams to the end on that one
  /// response; the token is not checked again mid-body, so a download that
  /// outlives its access token still completes.
  Future<OfflineItem> download({
    required Item item,
    required Series series,
    required Uri uri,
    required Future<Map<String, String>> Function() headers,
    Future<void> Function(String? usedAuthorization)? onUnauthorized,
  }) async {
    if (_items.containsKey(item.id)) return _items[item.id]!;
    if (_active.containsKey(item.id)) {
      throw StateError('Already downloading');
    }

    // Claimed before the first await, so a double tap cannot start two
    // downloads of the same file.
    _active[item.id] = ActiveDownload(
      itemId: item.id,
      seriesId: series.id,
      title: item.title,
      seriesTitle: series.title,
      receivedBytes: 0,
      totalBytes: item.sizeBytes,
      startedAt: DateTime.now(),
    );
    _cancelled.remove(item.id);
    notifyListeners();

    var client = _newClient();
    _clients[item.id] = client;
    IOSink? sink;
    File? partial;
    try {
      final dir = _dir ??= await _resolveDir();
      final target = File('${dir.path}/${item.id}.mp3');
      partial = File('${target.path}.part');

      var sent = await headers();
      var response = await client.send(http.Request('GET', uri)..headers.addAll(sent));
      if (response.statusCode == 401 && onUnauthorized != null) {
        // Drain and drop the refused response, refresh once, go again.
        await response.stream.drain<void>();
        if (_cancelled.contains(item.id)) throw const DownloadCancelled();
        await onUnauthorized(sent['Authorization']);
        client.close();
        client = _newClient();
        _clients[item.id] = client;
        sent = await headers();
        response = await client.send(http.Request('GET', uri)..headers.addAll(sent));
      }
      if (response.statusCode != 200) {
        throw HttpException('Download failed (${response.statusCode})');
      }

      final total = response.contentLength ?? item.sizeBytes;
      var received = 0;
      final sinceNotify = Stopwatch()..start();
      sink = partial.openWrite();
      await for (final chunk in response.stream) {
        if (_cancelled.contains(item.id)) break;
        sink.add(chunk);
        received += chunk.length;
        _active[item.id] = _active[item.id]!.withReceived(received, total);
        if (sinceNotify.elapsed >= _notifyEvery) {
          sinceNotify.reset();
          notifyListeners();
        }
      }
      if (_cancelled.contains(item.id)) throw const DownloadCancelled();
      await sink.flush();
      await sink.close();
      sink = null;

      // Only a complete file earns the real name, so a half-written episode can
      // never be mistaken for a downloaded one.
      if (await partial.exists()) {
        await partial.rename(target.path);
      }

      final saved = OfflineItem(
        itemId: item.id,
        seriesId: series.id,
        bookId: item.bookId,
        title: item.title,
        seriesTitle: series.title,
        path: target.path,
        bytes: await target.length(),
        at: DateTime.now(),
      );
      _items[item.id] = saved;
      await _persist();
      // Not awaited: the chapter is downloaded now, whatever the cover does,
      // and a bulk sweep should move straight on to the next chapter.
      unawaited(_fetchCover(
        item.artKey,
        item.bookCoverUri(Config.apiBase) ?? series.coverUri(Config.apiBase),
      ));
      return saved;
    } catch (_) {
      if (sink != null) {
        // Closed before the delete: an open handle can keep the file around.
        await sink.close();
        sink = null;
      }
      if (partial != null && await partial.exists()) {
        await partial.delete();
      }
      // A cancel surfaces as whatever the aborted client threw; name it.
      if (_cancelled.contains(item.id)) throw const DownloadCancelled();
      rethrow;
    } finally {
      if (sink != null) {
        await sink.close();
      }
      client.close();
      _clients.remove(item.id);
      _cancelled.remove(item.id);
      _active.remove(item.id);
      // Always one last notification, whatever the throttle skipped.
      notifyListeners();
    }
  }

  Future<void> remove(int itemId) async {
    final existing = _items.remove(itemId);
    if (existing != null) {
      final f = File(existing.path);
      if (await f.exists()) await f.delete();
    }
    await _persist();
    await _pruneCovers();
    notifyListeners();
  }

  // ------------------------------------------------- whole kanda / parvam

  int? _bulkSeriesId;
  int _bulkTotal = 0;
  int _bulkDone = 0;
  bool _bulkCancelled = false;
  Set<int> _bulkItemIds = const {};

  /// The series currently being pulled down whole, if any.
  int? get bulkSeriesId => _bulkSeriesId;

  bool isBulkActiveFor(int seriesId) => _bulkSeriesId == seriesId;

  int get bulkDone => _bulkDone;

  int get bulkTotal => _bulkTotal;

  double get bulkProgress => _bulkTotal == 0 ? 0 : _bulkDone / _bulkTotal;

  /// Bytes still to fetch for [items]: the honest number for a "Download all"
  /// button, because half a kanda may already be on the phone.
  int pendingBytes(List<Item> items) {
    var total = 0;
    for (final item in items) {
      if (!isDownloaded(item.id)) total += item.sizeBytes;
    }
    return total;
  }

  int downloadedCount(List<Item> items) =>
      items.where((i) => isDownloaded(i.id)).length;

  /// Downloads every chapter of [items] that is not on the phone yet, one at a
  /// time, skipping failures instead of aborting the whole kanda.
  ///
  /// Only one bulk job runs at once: two parallel sweeps on a phone network just
  /// halve each other's speed.
  Future<void> downloadSeries({
    required Series series,
    required List<Item> items,
    required Uri Function(int itemId) uriFor,
    required Future<Map<String, String>> Function() headers,
    Future<void> Function(String? usedAuthorization)? onUnauthorized,
  }) async {
    if (_bulkSeriesId != null) return;
    final todo = items.where((i) => !isDownloaded(i.id)).toList();
    if (todo.isEmpty) return;

    _bulkCancelled = false;
    _bulkSeriesId = series.id;
    _bulkTotal = todo.length;
    _bulkDone = 0;
    _bulkItemIds = {for (final i in todo) i.id};
    notifyListeners();
    try {
      for (final item in todo) {
        if (_bulkCancelled) break;
        try {
          await download(
            item: item,
            series: series,
            uri: uriFor(item.id),
            headers: headers,
            onUnauthorized: onUnauthorized,
          );
          _bulkDone++;
        } on Object {
          // One unreachable chapter must not strand the other 48.
        }
        notifyListeners();
      }
    } finally {
      _bulkSeriesId = null;
      _bulkCancelled = false;
      _bulkItemIds = const {};
      notifyListeners();
    }
  }

  /// Stops the sweep now, including the chapter in flight: waiting out a
  /// 170 MB chapter is not what "Cancel" means.
  void cancelBulk() {
    _bulkCancelled = true;
    for (final id in _bulkItemIds) {
      cancel(id);
    }
    notifyListeners();
  }

  /// Removes every downloaded chapter of a series.
  Future<void> removeSeries(List<Item> items) async {
    for (final item in items) {
      if (isDownloaded(item.id)) await remove(item.id);
    }
  }

  Future<void> clear() async {
    for (final item in _items.values) {
      final f = File(item.path);
      if (await f.exists()) {
        try {
          await f.delete();
        } on FileSystemException {
          // Keep clearing: one locked file must not strand the rest.
        }
      }
    }
    _items.clear();
    await _persist();
    await _pruneCovers();
    notifyListeners();
  }

  Future<Directory> _resolveDir() async {
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}/downloads');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode(_items.values.map((e) => e.toJson()).toList()),
    );
  }
}
