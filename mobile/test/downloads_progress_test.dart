import 'package:flutter_test/flutter_test.dart';
import 'package:sravanam/download_notifications.dart';
import 'package:sravanam/downloads.dart';
import 'package:sravanam/strings.dart';

const _mb = 1024 * 1024;

ActiveDownload _dl({
  int id = 1,
  String series = 'Shiva Parvam',
  required int received,
  required int total,
}) => ActiveDownload(
  itemId: id,
  seriesId: 7,
  title: 'Chapter $id',
  seriesTitle: series,
  receivedBytes: received,
  totalBytes: total,
  startedAt: DateTime(2026, 11, 29),
);

void main() {
  group('ActiveDownload.fraction', () {
    test('unknown size is indeterminate, not zero', () {
      expect(_dl(received: 0, total: 0).fraction, isNull);
      expect(_dl(received: 5 * _mb, total: 0).fraction, isNull);
    });

    test('tracks received over total', () {
      expect(_dl(received: 0, total: 100).fraction, 0);
      expect(_dl(received: 45, total: 100).fraction, closeTo(0.45, 1e-9));
    });

    test('never reaches 1 while running, even with every byte in', () {
      // Complete means renamed; until then the bar stops just short.
      expect(_dl(received: 100, total: 100).fraction, 0.99);
    });

    test('a server sending more than it promised does not overflow', () {
      expect(_dl(received: 250, total: 100).fraction, 0.99);
    });
  });

  group('humanSize', () {
    test('one decimal under 100 MB, whole numbers above', () {
      expect(humanSize(0), '0 MB');
      expect(humanSize(840 * 1024), '840 KB');
      expect(humanSize((12.3 * _mb).round()), '12.3 MB');
      expect(humanSize(170 * _mb), '170 MB');
      expect(humanSize(1280 * _mb), '1.25 GB');
    });
  });

  group('describeDownloads', () {
    test('nothing in flight means no notification', () {
      expect(
        describeDownloads(const [], bulkRunning: false, bulkDone: 0, bulkTotal: 0, lang: Lang.en),
        isNull,
      );
    });

    test('a stale bulk total does not keep the notification alive', () {
      // The store keeps bulkTotal after a sweep ends; only bulkRunning counts.
      expect(
        describeDownloads(const [], bulkRunning: false, bulkDone: 12, bulkTotal: 12, lang: Lang.en),
        isNull,
      );
    });

    test('one chapter: series, percentage and bytes', () {
      final n = describeDownloads(
        [_dl(received: (12.3 * _mb).round(), total: (27.4 * _mb).round())],
        bulkRunning: false,
        bulkDone: 0,
        bulkTotal: 0,
        lang: Lang.en,
      )!;
      expect(n.title, 'Downloading 1 chapter');
      expect(n.text, 'Shiva Parvam · 44% · 12.3 MB / 27.4 MB');
      expect(n.progress, 44);
    });

    test('a sweep counts the chapter in progress, not the ones done', () {
      final n = describeDownloads(
        [_dl(received: 10, total: 100)],
        bulkRunning: true,
        bulkDone: 2,
        bulkTotal: 12,
        lang: Lang.en,
      )!;
      expect(n.title, 'Downloading 3 of 12 chapters');
    });

    test('a sweep between chapters stays up, indeterminate', () {
      final n = describeDownloads(const [], bulkRunning: true, bulkDone: 4, bulkTotal: 12, lang: Lang.en)!;
      expect(n.title, 'Downloading 5 of 12 chapters');
      expect(n.progress, -1);
      expect(n.text, '');
    });

    test('the last chapter of a sweep never reads N+1 of N', () {
      final n = describeDownloads(const [], bulkRunning: true, bulkDone: 12, bulkTotal: 12, lang: Lang.en)!;
      expect(n.title, 'Downloading 12 of 12 chapters');
    });

    test('several chapters aggregate their bytes', () {
      final n = describeDownloads(
        [
          _dl(id: 1, received: 50 * _mb, total: 100 * _mb),
          _dl(id: 2, received: 0, total: 100 * _mb),
        ],
        bulkRunning: false,
        bulkDone: 0,
        bulkTotal: 0,
        lang: Lang.en,
      )!;
      expect(n.title, 'Downloading 2 chapters');
      expect(n.progress, 25);
      expect(n.text, 'Shiva Parvam · 25% · 50.0 MB / 200 MB');
    });

    test('any unknown size makes the whole bar indeterminate', () {
      final n = describeDownloads(
        [
          _dl(id: 1, received: 50 * _mb, total: 100 * _mb),
          _dl(id: 2, received: 3 * _mb, total: 0),
        ],
        bulkRunning: false,
        bulkDone: 0,
        bulkTotal: 0,
        lang: Lang.en,
      )!;
      expect(n.progress, -1);
      expect(n.text, 'Shiva Parvam · 53.0 MB');
    });

    test('all bytes in still reads 99%, not 100%', () {
      final n = describeDownloads(
        [_dl(received: 100, total: 100)],
        bulkRunning: false,
        bulkDone: 0,
        bulkTotal: 0,
        lang: Lang.en,
      )!;
      expect(n.progress, 99);
    });
  });

  group('describeDownloads in Telugu', () {
    test('a sweep puts both numbers in Telugu word order', () {
      final n = describeDownloads(
        [_dl(received: 10, total: 100)],
        bulkRunning: true,
        bulkDone: 2,
        bulkTotal: 12,
        lang: Lang.te,
      )!;
      expect(n.title, '12 అధ్యాయాలలో 3వది డౌన్‌లోడ్ అవుతోంది');
    });

    test('one chapter: title in Telugu, byte line unchanged', () {
      final n = describeDownloads(
        [_dl(received: (12.3 * _mb).round(), total: (27.4 * _mb).round())],
        bulkRunning: false,
        bulkDone: 0,
        bulkTotal: 0,
        lang: Lang.te,
      )!;
      expect(n.title, '1 అధ్యాయం డౌన్‌లోడ్ అవుతోంది');
      expect(n.text, 'Shiva Parvam · 44% · 12.3 MB / 27.4 MB');
      expect(n.progress, 44);
    });

    test('several chapters substitute the count', () {
      final n = describeDownloads(
        [
          _dl(id: 1, received: 1, total: 100),
          _dl(id: 2, received: 1, total: 100),
        ],
        bulkRunning: false,
        bulkDone: 0,
        bulkTotal: 0,
        lang: Lang.te,
      )!;
      expect(n.title, '2 అధ్యాయాలు డౌన్‌లోడ్ అవుతున్నాయి');
    });

    test('no placeholder survives into the title', () {
      for (final lang in Lang.values) {
        final n = describeDownloads(
          const [],
          bulkRunning: true,
          bulkDone: 2,
          bulkTotal: 12,
          lang: lang,
        )!;
        expect(n.title, isNot(contains('{')));
        expect(n.title, allOf(contains('3'), contains('12')));
      }
    });
  });
}
