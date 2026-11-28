import 'package:flutter_test/flutter_test.dart';
import 'package:sravanam/library_view.dart';
import 'package:sravanam/models.dart';

Series _series({
  required int id,
  required String title,
  String? category,
  int episodes = 10,
  double duration = 3600,
}) => Series(
  id: id,
  title: title,
  speaker: 'Chaganti Koteswara Rao',
  category: category ?? 'Mahabharatam_Chaganti',
  description: null,
  itemCount: episodes,
  durationS: duration,
  coverUrl: null,
);

Resume _resume(int itemId, int seriesId, String title, DateTime at) => Resume(
  itemId: itemId,
  positionS: 120,
  updatedAt: at,
  item: Item(
    id: itemId,
    seriesId: seriesId,
    title: title,
    indexNo: 1,
    durationS: 3000,
    sizeBytes: 1000,
  ),
  seriesTitle: 'S',
);

void main() {
  final catalog = [
    _series(id: 1, title: 'Sundara Kanda', category: 'Sampoorna_Ramayanam', episodes: 42, duration: 54000),
    _series(id: 2, title: 'Adi Parvam', episodes: 49, duration: 149000),
    _series(id: 3, title: 'Bhagavad Gita', category: 'Other_Source', episodes: 8, duration: 9000),
    _series(id: 4, title: 'Bala Kanda', category: 'Sampoorna_Ramayanam', episodes: 7, duration: 5400),
  ];

  List<Series> run({
    String query = '',
    String filter = '',
    LibrarySort sort = LibrarySort.az,
    List<Resume> resume = const [],
  }) => LibraryView.apply(
    series: catalog,
    query: query,
    filter: filter,
    sort: sort,
    latest: LibraryView.latestPerSeries(resume),
  );

  group('sort', () {
    test('A to Z is case-insensitive and alphabetical', () {
      expect(run().map((s) => s.title), [
        'Adi Parvam',
        'Bala Kanda',
        'Bhagavad Gita',
        'Sundara Kanda',
      ]);
    });

    test('traditional order follows the epic, not the alphabet', () {
      final epic = [
        _series(id: 1, title: 'Shanti Parvam', episodes: 16),
        _series(id: 2, title: 'Adi Parvam', episodes: 49),
        _series(id: 3, title: 'Sabha Parvam', episodes: 8),
      ];
      final order = LibraryView.apply(
        series: epic,
        query: '',
        filter: '',
        sort: LibrarySort.traditional,
        latest: const {},
      ).map((s) => s.title);
      expect(order, ['Adi Parvam', 'Sabha Parvam', 'Shanti Parvam']);
    });

    test('most episodes first, title as the tie-break', () {
      expect(run(sort: LibrarySort.episodes).map((s) => s.itemCount), [49, 42, 8, 7]);
    });

    test('longest first', () {
      expect(run(sort: LibrarySort.duration).map((s) => s.title).first, 'Adi Parvam');
      final durations = run(sort: LibrarySort.duration).map((s) => s.durationS).toList();
      expect(durations, [149000, 54000, 9000, 5400]);
    });

    test('recently played: in-progress series first, newest first, rest by title', () {
      final resume = [
        _resume(10, 4, 'Bala Kanda — 1', DateTime(2026, 11, 28, 10)),
        _resume(20, 1, 'Sundara Kanda — 1', DateTime(2026, 11, 27, 10)),
      ];
      final order = run(sort: LibrarySort.recent, resume: resume).map((s) => s.title);
      expect(order, ['Bala Kanda', 'Sundara Kanda', 'Adi Parvam', 'Bhagavad Gita']);
    });
  });

  group('filter', () {
    test('by category keeps only that group', () {
      final list = run(filter: 'Sampoorna_Ramayanam');
      expect(list.map((s) => s.title), ['Bala Kanda', 'Sundara Kanda']);
    });

    test('in-progress needs a resume row for that series', () {
      final resume = [_resume(10, 4, 'Bala Kanda — 1', DateTime(2026, 11, 28))];
      final list = run(filter: kInProgressFilter, resume: resume);
      expect(list.map((s) => s.id), [4]);
    });

    test('in-progress with nothing started is empty, not everything', () {
      expect(run(filter: kInProgressFilter), isEmpty);
    });
  });

  group('search', () {
    test('matches title, speaker and the raw category', () {
      expect(run(query: 'kanda').map((s) => s.title), ['Bala Kanda', 'Sundara Kanda']);
      expect(run(query: 'chaganti').length, 4);
      expect(run(query: 'sampoorna').map((s) => s.title), ['Bala Kanda', 'Sundara Kanda']);
    });

    test('is case-insensitive and trims', () {
      expect(run(query: '  ADI ').single.title, 'Adi Parvam');
    });

    test('combines with a filter', () {
      expect(run(query: 'kanda', filter: 'Sampoorna_Ramayanam').length, 2);
      expect(run(query: 'gita', filter: 'Sampoorna_Ramayanam'), isEmpty);
    });
  });

  group('helpers', () {
    test('categories keep catalogue order and drop duplicates', () {
      expect(LibraryView.categories(catalog), [
        'Sampoorna_Ramayanam',
        'Mahabharatam_Chaganti',
        'Other_Source',
      ]);
    });

    test('a finished chapter does not put its series in progress', () {
      final finished = Resume(
        itemId: 21,
        positionS: 8054,
        updatedAt: DateTime(2026, 11, 28),
        item: Item(
          id: 21,
          seriesId: 1,
          title: 'Bala Kanda — 2',
          indexNo: 2,
          durationS: 8054,
          sizeBytes: 1,
        ),
        seriesTitle: 'Bala Kanda',
      );
      final latest = LibraryView.latestPerSeries([finished]);
      expect(latest, isEmpty);
      expect(run(filter: kInProgressFilter, resume: [finished]), isEmpty);
    });

    test('latestPerSeries keeps the most recent row only', () {
      final resume = [
        _resume(21, 1, 'newer', DateTime(2026, 11, 28)),
        _resume(20, 1, 'older', DateTime(2026, 11, 1)),
      ];
      final latest = LibraryView.latestPerSeries(resume);
      expect(latest[1]!.item.title, 'newer');
    });

    test('category labels are humanised', () {
      expect(
        LibraryView.categoryLabel('Mahabharatam_Chaganti'),
        'Mahabharatam Chaganti',
      );
    });
  });
}
