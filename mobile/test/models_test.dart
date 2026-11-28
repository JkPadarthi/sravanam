import 'package:flutter_test/flutter_test.dart';
import 'package:sravanam/models.dart';

/// Payloads below are copied verbatim from the running server
/// (`GET /catalog/series`, `/catalog/series/1`, `/progress`, `/requests/mine`).
/// If the API changes shape, this test is the first thing that should fail.
void main() {
  test('a finished chapter is read from the server flag, not guessed', () {
    final started = Resume.fromJson({
      'item_id': 297,
      'position_s': 120.0,
      'finished': false,
      'updated_at': '2026-11-28T02:00:00+00:00',
      'item': {
        'id': 297,
        'series_id': 21,
        'title': 'Bala Kanda — 1',
        'index_no': 1,
        'duration_s': 7200.0,
        'size_bytes': 1,
      },
      'series_title': 'Bala Kanda',
    });
    expect(started.finished, isFalse);
    // copyWith lets the app mark it finished locally without losing the position.
    expect(started.copyWith(finishedFlag: true).finished, isTrue);
    expect(started.copyWith(finishedFlag: true).positionS, 120.0);
  });

  test('an old server without the flag still detects a finished chapter', () {
    final parked = Resume.fromJson({
      'item_id': 298,
      'position_s': 8054.0,
      'updated_at': '2026-11-28T02:00:00+00:00',
      'item': {
        'id': 298,
        'series_id': 21,
        'title': 'Bala Kanda — 2',
        'index_no': 2,
        'duration_s': 8054.0,
        'size_bytes': 1,
      },
      'series_title': 'Bala Kanda',
    });
    expect(parked.finished, isTrue);
  });

  test('Series parses the list payload and resolves a relative cover', () {
    final series = Series.fromJson({
      'id': 1,
      'title': 'Adi Parvam',
      'speaker': 'Chaganti Koteswara Rao',
      'category': 'Mahabharatam_Chaganti',
      'description': null,
      'sort_order': 0,
      'item_count': 49,
      'duration_s': 149659.74204081632,
      'cover_url': '/catalog/series/1/cover?v=1795798660',
    });

    expect(series.id, 1);
    expect(series.title, 'Adi Parvam');
    expect(series.itemCount, 49);
    expect(series.durationS, closeTo(149659.74, 0.01));
    expect(
      series.coverUri('http://100.111.215.112:8110').toString(),
      'http://100.111.215.112:8110/catalog/series/1/cover?v=1795798660',
    );
  });

  test('Series tolerates a missing cover and an absolute cover url', () {
    final noCover = Series.fromJson({'id': 2, 'title': 'X', 'cover_url': null});
    expect(noCover.coverUri('http://host'), isNull);

    final absolute = Series.fromJson({
      'id': 3,
      'title': 'Y',
      'cover_url': 'https://cdn.example/cover.png',
    });
    expect(absolute.coverUri('http://host').toString(), 'https://cdn.example/cover.png');
  });

  test('SeriesDetail parses items', () {
    final detail = SeriesDetail.fromJson({
      'series': {'id': 1, 'title': 'Adi Parvam', 'item_count': 49},
      'items': [
        {
          'id': 1,
          'series_id': 1,
          'title': 'Adi Parvam — 1',
          'index_no': 1,
          'duration_s': 3250.285714285714,
          'size_bytes': 27491894,
        },
      ],
    });

    expect(detail.series.title, 'Adi Parvam');
    expect(detail.items, hasLength(1));
    expect(detail.items.first.durationS, closeTo(3250.28, 0.01));
  });

  test('Resume parses the joined progress payload and computes a fraction', () {
    final resume = Resume.fromJson({
      'item_id': 1,
      'position_s': 123.5,
      'updated_at': '2026-11-27T19:05:21.461717Z',
      'item': {
        'id': 1,
        'series_id': 1,
        'title': 'Adi Parvam — 1',
        'index_no': 1,
        'duration_s': 3250.285714285714,
        'size_bytes': 27491894,
      },
      'series_title': 'Adi Parvam',
    });

    expect(resume.itemId, 1);
    expect(resume.seriesTitle, 'Adi Parvam');
    expect(resume.fraction, closeTo(0.038, 0.001));
    expect(resume.updatedAt.isUtc, isFalse);
  });

  test('Resume.finished recognises a chapter played to the end', () {
    Resume at(double position, double duration) => Resume(
      itemId: 1,
      positionS: position,
      updatedAt: DateTime.utc(2026, 11, 28),
      item: Item(
        id: 1,
        seriesId: 1,
        title: 'Bala Kanda — 2',
        indexNo: 2,
        durationS: duration,
        sizeBytes: 1,
      ),
      seriesTitle: 'Bala Kanda',
    );

    // The web client stores exactly `duration` when a chapter ends.
    expect(at(8054, 8054).finished, isTrue);
    expect(at(8040, 8054).finished, isTrue); // within the 20 s tail
    expect(at(36, 8054).finished, isFalse);
    expect(at(0, 0).finished, isFalse); // unknown duration is not "finished"
  });

  test('MyRequest parses a request row, including a null resolver', () {
    final request = MyRequest.fromJson({
      'id': 2,
      'title': 'Smoke test request',
      'notes': '',
      'status': 'open',
      'resolved_item_id': null,
      'created_at': '2026-11-27T19:05:21.731679Z',
    });

    expect(request.id, 2);
    expect(request.status, 'open');
    expect(request.resolvedItemId, isNull);
  });

  test('User parses and derives an initial', () {
    final user = User.fromJson({
      'id': 4,
      'name': 'Hermes Smoke',
      'email': 'hermes@example.com',
      'is_admin': false,
      'created_at': '2026-11-27T19:05:16.569117Z',
    });

    expect(user.initial, 'H');
    expect(user.isAdmin, isFalse);
  });

  test('SeriesDetail sorts chapters by index_no whatever order the server sent', () {
    final detail = SeriesDetail.fromJson({
      'series': {'id': 1, 'title': 'Adi Parvam', 'item_count': 3},
      'items': [
        {'id': 30, 'series_id': 1, 'title': 'c', 'index_no': 3, 'duration_s': 1, 'size_bytes': 1},
        {'id': 10, 'series_id': 1, 'title': 'a', 'index_no': 1, 'duration_s': 1, 'size_bytes': 1},
        {'id': 20, 'series_id': 1, 'title': 'b', 'index_no': 2, 'duration_s': 1, 'size_bytes': 1},
      ],
    });

    expect(detail.items.map((i) => i.indexNo), [1, 2, 3]);
    expect(detail.items.map((i) => i.title), ['a', 'b', 'c']);
  });

  test('OfflineItem round trips through prefs json', () {
    final saved = OfflineItem(
      itemId: 9,
      seriesId: 1,
      title: 'Adi Parvam — 9',
      seriesTitle: 'Adi Parvam',
      path: '/data/downloads/9.mp3',
      bytes: 27491894,
      at: DateTime.utc(2026, 11, 27, 19),
    );

    final back = OfflineItem.fromJson(saved.toJson());
    expect(back.itemId, 9);
    expect(back.path, '/data/downloads/9.mp3');
    expect(back.bytes, 27491894);
  });
}
