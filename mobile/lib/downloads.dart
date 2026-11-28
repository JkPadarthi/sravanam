import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Offline audio, kept in app-private storage.
///
/// Never a shared Downloads folder: these files are the app's own cache, the
/// index lives in preferences, and deleting the app takes them with it.
class DownloadStore extends ChangeNotifier {
  DownloadStore();

  static const String _prefsKey = 'offline.index.v2';

  final Map<int, OfflineItem> _items = {};
  final Map<int, double> _progress = {};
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

  bool isDownloading(int itemId) => _progress.containsKey(itemId);

  /// 0..1, or null while the total size is unknown.
  double? progressOf(int itemId) => _progress[itemId];

  String? pathOf(int itemId) => _items[itemId]?.path;

  Future<void> load() async {
    final root = await getApplicationSupportDirectory();
    _dir = Directory('${root.path}/downloads');
    if (!await _dir!.exists()) {
      await _dir!.create(recursive: true);
    }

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
  }

  Future<OfflineItem> download({
    required Item item,
    required Series series,
    required Uri uri,
    required Map<String, String> headers,
  }) async {
    if (_items.containsKey(item.id)) return _items[item.id]!;
    if (_progress.containsKey(item.id)) {
      throw StateError('Already downloading');
    }

    final dir = _dir ??= await _resolveDir();
    final target = File('${dir.path}/${item.id}.mp3');
    final partial = File('${target.path}.part');

    _progress[item.id] = 0;
    notifyListeners();

    final client = http.Client();
    IOSink? sink;
    try {
      final request = http.Request('GET', uri)..headers.addAll(headers);
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw HttpException('Download failed (${response.statusCode})');
      }

      final total = response.contentLength ?? item.sizeBytes;
      var received = 0;
      sink = partial.openWrite();
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          _progress[item.id] = (received / total).clamp(0.0, 0.99);
          notifyListeners();
        }
      }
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
        title: item.title,
        seriesTitle: series.title,
        path: target.path,
        bytes: await target.length(),
        at: DateTime.now(),
      );
      _items[item.id] = saved;
      await _persist();
      return saved;
    } catch (_) {
      if (await partial.exists()) {
        await partial.delete();
      }
      rethrow;
    } finally {
      if (sink != null) {
        await sink.close();
      }
      client.close();
      _progress.remove(item.id);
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
    notifyListeners();
  }

  // ------------------------------------------------- whole kanda / parvam

  int? _bulkSeriesId;
  int _bulkTotal = 0;
  int _bulkDone = 0;
  bool _bulkCancelled = false;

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
    required Map<String, String> headers,
  }) async {
    if (_bulkSeriesId != null) return;
    final todo = items.where((i) => !isDownloaded(i.id)).toList();
    if (todo.isEmpty) return;

    _bulkCancelled = false;
    _bulkSeriesId = series.id;
    _bulkTotal = todo.length;
    _bulkDone = 0;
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
      notifyListeners();
    }
  }

  void cancelBulk() {
    _bulkCancelled = true;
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
