import 'package:flutter_test/flutter_test.dart';
import 'package:sravanam/download_notifications.dart';
import 'package:sravanam/downloads.dart';
import 'package:sravanam/strings.dart';
import 'package:sravanam/telugu_titles.dart';

// The exact strings /catalog/series serves. A server rename should break this
// list on purpose, so the map is updated rather than silently falling back.
const _catalogue = [
  'Adi Parvam',
  'Sabha Parvam',
  'Aranya Parvam',
  'Virata Parvam',
  'Udyoga Parvam',
  'Bheeshma Parvam',
  'Drona Parvam',
  'Karna Parvam',
  'Salya Parvam',
  'Sauptika Parvam',
  'Stree Parvam',
  'Shanti Parvam',
  'Anushasana Parvam',
  'Aswamedha Parvam',
  'Ashramavasa Parvam',
  'Mausala Parvam',
  'Mahaprasthanika Parvam',
  'Svargarohana Parvam',
  'Bala Kanda',
  'Ayodhya Kanda',
  'Aranya Kanda',
  'Kishkindha Kanda',
  'Sundara Kanda',
  'Yuddha Kanda',
  'Bhagavad Gita',
  'Srimad Bhagavatam',
];

void main() {
  test('the catalogue has 26 series', () {
    expect(_catalogue.toSet(), hasLength(26));
  });

  test('every catalogue series has a Telugu name', () {
    for (final en in _catalogue) {
      final te = seriesTitle(en, Lang.te);
      expect(te, isNotEmpty, reason: en);
      expect(te, isNot(en), reason: en);
    }
  });

  test('English leaves every title alone', () {
    for (final en in _catalogue) {
      expect(seriesTitle(en, Lang.en), en);
      expect(itemTitle('$en — 3', Lang.en), '$en — 3');
    }
  });

  test('an episode title translates its series and keeps its number', () {
    expect(itemTitle('Bala Kanda — 5', Lang.te), 'బాల కాండ — 5');
    for (final en in _catalogue) {
      final te = itemTitle('$en — 42', Lang.te);
      expect(te, '${seriesTitle(en, Lang.te)} — 42');
      expect(te, endsWith(' — 42'));
    }
  });

  test('anything outside the catalogue shape comes back untouched', () {
    for (final raw in [
      'Ramayana Overview — 1',
      'Bala Kanda',
      'Bala Kanda - 5',
      ' — 5',
      '',
    ]) {
      expect(itemTitle(raw, Lang.te), raw, reason: raw);
    }
    expect(seriesTitle('Unknown Series', Lang.te), 'Unknown Series');
    expect(seriesTitle('', Lang.te), '');
  });

  test('the download notification names the series in Telugu', () {
    final n = describeDownloads(
      [
        ActiveDownload(
          itemId: 1,
          seriesId: 1,
          title: 'Bala Kanda — 5',
          seriesTitle: 'Bala Kanda',
          receivedBytes: 10,
          totalBytes: 100,
          startedAt: DateTime(2026, 11, 29),
        ),
      ],
      bulkRunning: false,
      bulkDone: 0,
      bulkTotal: 0,
      lang: Lang.te,
    )!;
    expect(n.text, startsWith('బాల కాండ · '));
  });
}
