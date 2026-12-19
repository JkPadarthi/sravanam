import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sravanam/api.dart';
import 'package:sravanam/downloads.dart';
import 'package:sravanam/models.dart';
import 'package:sravanam/native_player.dart';
import 'package:sravanam/player.dart';

/// Access tokens now live 15 minutes; chapters last an hour and downloads can
/// take longer. These tests expire the token in the middle and check that
/// nothing dies.

/// A server where only the CURRENT token is valid: `old` until the first
/// refresh, then `new1`, and so on — an expired token gets 401 like the real one.
class MediaServer {
  int rotation = 0;
  int refreshCalls = 0;
  String get valid => rotation == 0 ? 'old' : 'new$rotation';

  Future<http.Response> handle(http.Request req) async {
    final path = req.url.path;
    if (path == '/auth/refresh') {
      refreshCalls++;
      rotation++;
      return http.Response(
        jsonEncode({
          'access_token': valid,
          'refresh_token': 'r${rotation + 1}',
          'expires_in': 900,
        }),
        200,
      );
    }
    if (req.headers['Authorization'] != 'Bearer $valid') {
      return http.Response('{"detail":"Invalid token"}', 401);
    }
    final signed = RegExp(r'^/media/(\d+)/url$').firstMatch(path);
    if (signed != null) {
      final id = signed.group(1);
      return http.Response(
        '{"stream":"/media/$id/stream?uid=1&exp=9999999999&sig=s$id",'
        '"download":"/media/$id/download?uid=1&exp=9999999999&sig=s$id","expires_in":21600}',
        200,
      );
    }
    if (path.startsWith('/media/') && path.endsWith('/download')) {
      return http.Response.bytes(List<int>.filled(4096, 7), 200);
    }
    if (path.contains('/cover')) return http.Response('', 404);
    return http.Response('[]', 200);
  }
}

class FakeNativeAudio extends NativeAudio {
  final StreamController<MediaSnapshot> events = StreamController<MediaSnapshot>.broadcast();
  final List<String?> authorizations = [];
  final List<Map<String, Object?>> queues = [];

  @override
  Stream<MediaSnapshot> get stream => events.stream;

  @override
  void start() {}

  @override
  Future<void> setAuthorization(String? value) async => authorizations.add(value);

  @override
  Future<void> setQueue({
    required List<Map<String, Object?>> items,
    required int index,
    required Duration position,
    required Map<String, String> headers,
  }) async {
    queues.add({'items': items, 'index': index, 'position': position, 'headers': headers});
  }

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async => events.close();
}

const _series = Series(
  id: 3,
  title: 'Ramayanam',
  speaker: 'Chaganti',
  category: 'Itihasa',
  description: null,
  itemCount: 6,
  durationS: 6 * 3600,
  coverUrl: null,
);

List<Item> _items(int n) => [
  for (var i = 1; i <= n; i++)
    Item(id: i, seriesId: 3, title: 'Bala $i', indexNo: i, durationS: 3600, sizeBytes: 4096),
];

Api _api(MediaServer server, MockClient client) => Api(client: client)
  ..restorePair(TokenPair(
    access: 'old',
    refresh: 'r1',
    accessExpiresAt: DateTime.now().add(const Duration(minutes: 10)),
  ));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('sravanam-media-auth');
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  PlaybackService player(Api api, FakeNativeAudio native) => PlaybackService(
    api: api,
    downloads: DownloadStore(directory: tmp),
    onSaveProgress: (id, pos, rewind) async {},
    onFinished: (id) async {},
    native: native,
  );

  group('mid-stream', () {
    test('expired access token mid-stream: the new token reaches the native player, queue untouched', () async {
      final server = MediaServer();
      final api = _api(server, MockClient(server.handle));
      final native = FakeNativeAudio();
      final playback = player(api, native);

      await playback.openSeries(series: _series, items: _items(6), index: 0);
      expect(native.queues, hasLength(1));
      expect(native.authorizations.last, 'Bearer old');

      // Minute 15: the access token dies on the server; the next API call (a
      // progress save, the heartbeat) gets 401 and rotates it.
      server.rotation = 1;
      await api.resume();
      expect(server.refreshCalls, 1);

      expect(native.authorizations.last, 'Bearer ${server.valid}',
          reason: 'the next Range request ExoPlayer opens carries the live token');
      expect(native.queues, hasLength(1), reason: 'no reload, no audible gap');
      playback.dispose();
    });

    test('the current chapter and the next few play from signed links that need no token', () async {
      final server = MediaServer();
      final api = _api(server, MockClient(server.handle));
      final native = FakeNativeAudio();
      final playback = player(api, native);

      await playback.openSeries(series: _series, items: _items(6), index: 1);

      final urls = [
        for (final m in (native.queues.single['items']! as List<Object?>).cast<Map<String, Object?>>())
          m['url']! as String,
      ];
      // Chapters 2..5 (index 1 + window of 4): signed, so they keep playing to
      // the end with the app swiped away and nobody refreshing tokens.
      for (final u in urls.sublist(1, 1 + PlaybackService.signedWindow)) {
        expect(Uri.parse(u).queryParameters['sig'], isNotNull, reason: u);
      }
      // Outside the window: the header'd stream, kept fresh by the app.
      expect(Uri.parse(urls[0]).queryParameters.containsKey('sig'), isFalse);
      expect(Uri.parse(urls[5]).queryParameters.containsKey('sig'), isFalse);
      playback.dispose();
    });

    test('a 401 from the native player mid-chapter: one refresh, reopened at the same position', () async {
      final server = MediaServer();
      final api = _api(server, MockClient(server.handle));
      final native = FakeNativeAudio();
      final playback = player(api, native);
      await playback.openSeries(series: _series, items: _items(3), index: 0);

      native.events.add(const MediaSnapshot(
        position: Duration(minutes: 25),
        duration: Duration(hours: 1),
        index: 0,
        itemId: '1',
        playing: false,
        state: 'error',
        error: 'ERROR_CODE_IO_BAD_HTTP_STATUS: Source error <- InvalidResponseCodeException HTTP 401',
      ));
      await pumpEventQueue(times: 100);

      expect(server.refreshCalls, 1);
      expect(native.queues, hasLength(2));
      expect(native.queues.last['position'], const Duration(minutes: 25));
      expect(native.queues.last['index'], 0);
      expect((native.queues.last['headers']! as Map<String, String>)['Authorization'], 'Bearer new1');

      // A second 401 right away does not loop.
      native.events.add(const MediaSnapshot(
        position: Duration(minutes: 25),
        duration: Duration(hours: 1),
        index: 0,
        itemId: '1',
        playing: false,
        state: 'error',
        error: 'Source error <- InvalidResponseCodeException HTTP 401 (again)',
      ));
      await pumpEventQueue(times: 100);
      expect(server.refreshCalls, 1);
      playback.dispose();
    });
  });

  group('mid-download', () {
    test('token expired before a chapter starts: one refresh, the download completes', () async {
      final server = MediaServer();
      final api = _api(server, MockClient(server.handle));
      // "old" dies on the server while the phone still thinks it has minutes
      // (the tap came just before the 15-minute mark).
      server.rotation = 5;
      final store = DownloadStore(clientFactory: () => MockClient(server.handle), directory: tmp);

      final saved = await store.download(
        item: _items(1).single,
        series: _series,
        uri: api.downloadUri(1),
        headers: api.freshMediaHeaders,
        onUnauthorized: api.recoverFromUnauthorized,
      );

      expect(File(saved.path).lengthSync(), 4096);
      expect(server.refreshCalls, 1);
      expect(store.isDownloaded(1), isTrue);
      store.dispose();
    });

    test('a bulk sweep outliving the token: later chapters use the rotated token', () async {
      final server = MediaServer();
      final api = _api(server, MockClient(server.handle));
      var served = 0;
      // After the first chapter the token "expires" (the server rotates on its
      // side), exactly what happens 15 minutes into a long sweep.
      final store = DownloadStore(
        clientFactory: () => MockClient((req) async {
          final res = await server.handle(req);
          if (req.url.path.endsWith('/download') && res.statusCode == 200) {
            served++;
            if (served == 1) server.rotation = 7;
          }
          return res;
        }),
        directory: tmp,
      );

      await store.downloadSeries(
        series: _series,
        items: _items(3),
        uriFor: api.downloadUri,
        headers: api.freshMediaHeaders,
        onUnauthorized: api.recoverFromUnauthorized,
      );

      expect(store.count, 3, reason: 'no chapter stranded by a dead token');
      expect(server.refreshCalls, 1);
      store.dispose();
    });

    test('a download whose token expires while the body is streaming still completes', () async {
      final server = MediaServer();
      final api = _api(server, MockClient(server.handle));
      final store = DownloadStore(
        clientFactory: () => MockClient.streaming((req, body) async {
          if (req.headers['Authorization'] != 'Bearer ${server.valid}') {
            return http.StreamedResponse(Stream.value(utf8.encode('{}')), 401);
          }
          // Halfway through the body the access token dies on the server.
          final chunks = StreamController<List<int>>();
          unawaited(() async {
            chunks.add(List<int>.filled(2048, 1));
            await Future<void>.delayed(const Duration(milliseconds: 5));
            server.rotation = 9;
            chunks.add(List<int>.filled(2048, 2));
            await chunks.close();
          }());
          return http.StreamedResponse(chunks.stream, 200, contentLength: 4096);
        }),
        directory: tmp,
      );

      final saved = await store.download(
        item: _items(1).single,
        series: _series,
        uri: api.downloadUri(1),
        headers: api.freshMediaHeaders,
        onUnauthorized: api.recoverFromUnauthorized,
      );

      expect(File(saved.path).lengthSync(), 4096);
      expect(server.refreshCalls, 0, reason: 'one response, checked once at the start');
      store.dispose();
    });
  });
}
