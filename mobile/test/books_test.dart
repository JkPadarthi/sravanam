import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sravanam/models.dart';
import 'package:sravanam/widgets.dart';

/// The catalogue gained a middle level: series → book → chapter. These pin the
/// wire shape, including the older payloads that have no books at all.
void main() {
  group('Book', () {
    test('parses a book with its own art', () {
      final b = Book.fromJson({
        'id': 19,
        'series_id': 28,
        'title': 'Bala Kanda',
        'sort_order': 0,
        'item_count': 7,
        'duration_s': 54600.0,
        'cover_url': '/catalog/books/19/cover?v=1795798660',
      });
      expect(b.id, 19);
      expect(b.seriesId, 28);
      expect(b.title, 'Bala Kanda');
      expect(b.sortOrder, 0);
      expect(b.itemCount, 7);
      expect(b.coverUri('https://example.org').toString(),
          'https://example.org/catalog/books/19/cover?v=1795798660');
    });

    test('a book without art has no cover', () {
      final b = Book.fromJson({'id': 1, 'series_id': 2, 'title': 'Adi Parvam'});
      expect(b.coverUri('https://example.org'), isNull);
    });
  });

  group('SeriesDetail', () {
    Map<String, dynamic> payload({bool withBooks = true}) => {
          'series': {
            'id': 28,
            'title': 'Sampoorna Ramayanam',
            'speaker': 'Chaganti Koteswara Rao',
            'category': 'Sampoorna_Ramayanam',
            'sort_order': 0,
            'item_count': 2,
            'duration_s': 7200.0,
            'cover_url': null,
          },
          if (withBooks)
            'books': [
              {'id': 19, 'series_id': 28, 'title': 'Bala Kanda', 'sort_order': 0},
              {'id': 20, 'series_id': 28, 'title': 'Ayodhya Kanda', 'sort_order': 1},
            ],
          'items': [
            {
              'id': 301,
              'series_id': 28,
              'title': 'Bala Kanda — 7',
              'index_no': 7,
              'duration_s': 3600.0,
              'size_bytes': 1,
              'book_id': 19,
              'book_title': 'Bala Kanda',
            },
            {
              'id': 302,
              'series_id': 28,
              'title': 'Ayodhya Kanda — 1',
              'index_no': 8,
              'duration_s': 3600.0,
              'size_bytes': 1,
              'book_id': 20,
              'book_title': 'Ayodhya Kanda',
            },
          ],
        };

    test('keeps the books and each chapter’s book', () {
      final d = SeriesDetail.fromJson(payload());
      expect(d.books.map((b) => b.title), ['Bala Kanda', 'Ayodhya Kanda']);
      expect(d.items.first.bookId, 19);
      expect(d.items.first.bookTitle, 'Bala Kanda');
      // Chapter numbering is the epic's, not the book's.
      expect(d.items.map((i) => i.indexNo), [7, 8]);
    });

    test('an older payload with no books still parses', () {
      final d = SeriesDetail.fromJson(payload(withBooks: false));
      expect(d.books, isEmpty);
      expect(d.items.length, 2);
      // …and chapters without book fields must not blow up either.
      final old = Item.fromJson({
        'id': 1,
        'series_id': 2,
        'title': 'Old chapter',
        'index_no': 1,
        'duration_s': 10.0,
        'size_bytes': 1,
      });
      expect(old.bookId, isNull);
      expect(old.bookTitle, isNull);
    });
  });

  group('Cover', () {
    testWidgets('wears the art it is handed, not the series cover',
        (tester) async {
      const series = Series(
        id: 28,
        title: 'Sampoorna Ramayanam',
        speaker: 'Chaganti Koteswara Rao',
        category: 'Sampoorna_Ramayanam',
        description: null,
        itemCount: 42,
        durationS: 100.0,
        coverUrl: '/catalog/series/28/cover?v=1',
      );
      await tester.pumpWidget(MaterialApp(
        home: Cover(
          series: series,
          baseUrl: 'https://example.org',
          size: 62,
          uriOverride: Uri.parse('https://example.org/catalog/books/20/cover?v=2'),
        ),
      ));
      final img = tester.widget<Image>(find.byType(Image));
      expect((img.image as NetworkImage).url,
          'https://example.org/catalog/books/20/cover?v=2');
    });
  });

  group('chapter art', () {
    Item chapter({int? bookId}) => Item.fromJson({
          'id': 290, 'series_id': 28, 'title': 'Ayodhya Kanda — 1',
          'index_no': 8, 'duration_s': 60.0, 'size_bytes': 1,
          if (bookId != null) 'book_id': bookId,
        });

    test('a chapter with a book wears the book art, not the epic', () {
      final it = chapter(bookId: 20);
      expect(it.artKey, 'b20');
      expect(it.bookCoverUri('https://example.org').toString(),
          'https://example.org/catalog/books/20/cover');
    });

    test('a bookless chapter falls back to its series', () {
      final it = chapter();
      expect(it.artKey, 's28');
      expect(it.bookCoverUri('https://example.org'), isNull);
    });

    test('offline index keeps the book, and tolerates an old one without it', () {
      final withBook = OfflineItem.fromJson({
        'item_id': 290, 'series_id': 28, 'title': 't', 'series_title': 's',
        'path': '/x', 'bytes': 1, 'at': '2026-12-12T00:00:00Z', 'book_id': 20,
      });
      expect(withBook.artKey, 'b20');
      expect(withBook.toJson()['book_id'], 20);

      final old = OfflineItem.fromJson({
        'item_id': 290, 'series_id': 28, 'title': 't', 'series_title': 's',
        'path': '/x', 'bytes': 1, 'at': '2026-12-12T00:00:00Z',
      });
      expect(old.artKey, 's28');
      expect(old.bookCoverUri('https://example.org'), isNull);
    });
  });
}
