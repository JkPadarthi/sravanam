// Live contract check for the Dart API client.
//
//   dart run tool/smoke.dart
//   BASE=http://100.111.215.112:8110 SMOKE_EMAIL=... SMOKE_PASSWORD=... dart run tool/smoke.dart
//
// Not a unit test: this talks to the real FastAPI server and proves the exact
// payload shapes the app parses, the Authorization header on /media, and that
// Range requests work (which is what makes seeking instant).
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:sravanam/api.dart';
import 'package:sravanam/config.dart';

int _failures = 0;

void check(String label, bool ok, [String extra = '']) {
  stdout.writeln('${ok ? 'PASS' : 'FAIL'}  $label${extra.isEmpty ? '' : '  [$extra]'}');
  if (!ok) _failures++;
}

Future<void> main(List<String> args) async {
  final base = Config.normaliseBase(
    Platform.environment['BASE'] ?? Config.fallbackBaseUrl,
  );
  final api = Api(baseUrl: base);
  stdout.writeln('server: $base');

  // --------------------------------------------------------------- catalogue
  final series = await api.series();
  check('GET /catalog/series', series.isNotEmpty, '${series.length} series');

  final first = series.first;
  final cover = first.coverUri(base);
  check('cover url resolves', cover != null, cover?.toString() ?? 'none');
  if (cover != null) {
    final res = await http.get(cover);
    check('GET cover', res.statusCode == 200, '${res.bodyBytes.length} bytes');
  }

  final detail = await api.seriesDetail(first.id);
  check(
    'GET /catalog/series/{id}',
    detail.items.isNotEmpty,
    '${detail.items.length} items, "${detail.items.first.title}"',
  );

  // -------------------------------------------------------------------- auth
  final email = Platform.environment['SMOKE_EMAIL'];
  final password = Platform.environment['SMOKE_PASSWORD'];
  if (email == null || password == null) {
    stdout.writeln('\nSKIP  auth/progress/requests — set SMOKE_EMAIL and SMOKE_PASSWORD');
    stdout.writeln(_failures == 0 ? '\nALL CHECKS PASSED (catalogue only)' : '\nFAILURES: $_failures');
    exit(_failures == 0 ? 0 : 1);
  }

  final auth = await api.login(email: email, password: password);
  api.token = auth.token;
  check('POST /auth/login', auth.token.isNotEmpty, 'user ${auth.user.email}');

  final me = await api.me();
  check('GET /auth/me', me.id == auth.user.id, me.name);

  // ------------------------------------------------------------------ media
  final item = detail.items.first;
  final stream = await http.get(
    api.streamUri(item.id),
    headers: api.mediaHeaders,
  );
  check(
    'GET /media/{id}/stream with Authorization',
    stream.statusCode == 200,
    '${stream.headers['content-length']} bytes, ${stream.headers['content-type']}',
  );

  final range = await http.get(
    api.streamUri(item.id),
    headers: {...api.mediaHeaders, 'Range': 'bytes=500000-500999'},
  );
  check(
    'Range request (seek)',
    range.statusCode == 206 && range.bodyBytes.length == 1000,
    '${range.statusCode} / ${range.bodyBytes.length} bytes',
  );

  // --------------------------------------------------------------- progress
  await api.putProgress(item.id, 42.0);
  final resume = await api.resume();
  final row = resume.where((r) => r.itemId == item.id).firstOrNull;
  check(
    'PUT /progress + GET /progress round trip',
    row != null && (row.positionS - 42.0).abs() < 0.001,
    row == null ? 'no row' : '${row.positionS}s in "${row.seriesTitle}"',
  );

  await api.clearProgress(item.id);
  final after = await api.resume();
  check('DELETE /progress', after.every((r) => r.itemId != item.id));

  // --------------------------------------------------------------- requests
  final created = await api.createRequest(
    title: 'Smoke test ${DateTime.now().toIso8601String()}',
    notes: 'created by tool/smoke.dart',
  );
  final mine = await api.myRequests();
  check(
    'POST /requests + GET /requests/mine',
    mine.any((r) => r.id == created.id),
    'request #${created.id} (${created.status})',
  );

  stdout.writeln(
    _failures == 0 ? '\nALL CHECKS PASSED' : '\nFAILURES: $_failures',
  );
  exit(_failures == 0 ? 0 : 1);
}
