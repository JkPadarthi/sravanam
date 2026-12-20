/// Wire models. Field names mirror `/openapi.json` exactly — the API is the
/// contract, and it is generated from Pydantic schemas, so no hand-mapping.
library;

double? _d(Object? v) => v == null ? null : (v as num).toDouble();
double _dd(Object? v) => _d(v) ?? 0;

int? _i(Object? v) => v == null ? null : (v as num).toInt();
int _ii(Object? v) => _i(v) ?? 0;

class User {
  const User({
    required this.id,
    required this.name,
    required this.email,
    required this.isAdmin,
    this.emailVerified,
    this.lang,
  });

  final int id;
  final String name;
  final String email;
  final bool isAdmin;

  /// From `GET /auth/me`; null when the response did not say (sign-in
  /// responses, a v1.8.9 cache).
  final bool? emailVerified;

  /// The language the server mails this account in ('te' / 'en'), from
  /// `GET /auth/me`; null when it was never reported (mails are bilingual).
  final String? lang;

  User copyWith({bool? emailVerified, String? lang}) => User(
    id: id,
    name: name,
    email: email,
    isAdmin: isAdmin,
    emailVerified: emailVerified ?? this.emailVerified,
    lang: lang ?? this.lang,
  );

  String get initial {
    final n = name.trim();
    if (n.isEmpty) return email.isEmpty ? '?' : email[0].toUpperCase();
    return n[0].toUpperCase();
  }

  factory User.fromJson(Map<String, dynamic> j) => User(
    id: _ii(j['id']),
    name: (j['name'] as String?) ?? '',
    email: (j['email'] as String?) ?? '',
    isAdmin: (j['is_admin'] as bool?) ?? false,
    emailVerified: j['email_verified'] as bool?,
    lang: j['lang'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'is_admin': isAdmin,
    if (emailVerified != null) 'email_verified': emailVerified,
    if (lang != null) 'lang': lang,
  };
}

class Series {
  const Series({
    required this.id,
    required this.title,
    required this.speaker,
    required this.category,
    required this.description,
    required this.itemCount,
    required this.durationS,
    required this.coverUrl,
  });

  final int id;
  final String title;
  final String speaker;
  final String category;
  final String? description;
  final int itemCount;
  final double durationS;

  /// Relative (`/catalog/series/1/cover?v=…`) because the API and the client
  /// can live on different hosts. Resolve with [coverUri].
  final String? coverUrl;

  Uri? coverUri(String baseUrl) {
    final raw = coverUrl;
    if (raw == null || raw.isEmpty) return null;
    final u = Uri.tryParse(raw);
    if (u == null) return null;
    if (u.hasScheme) return u;
    return Uri.parse('$baseUrl${raw.startsWith('/') ? '' : '/'}$raw');
  }

  factory Series.fromJson(Map<String, dynamic> j) => Series(
    id: _ii(j['id']),
    title: (j['title'] as String?) ?? '',
    speaker: (j['speaker'] as String?) ?? '',
    category: (j['category'] as String?) ?? '',
    description: j['description'] as String?,
    itemCount: _ii(j['item_count']),
    durationS: _dd(j['duration_s']),
    coverUrl: j['cover_url'] as String?,
  );
}

class Item {
  const Item({
    required this.id,
    required this.seriesId,
    required this.title,
    required this.indexNo,
    required this.durationS,
    required this.sizeBytes,
    this.bookId,
    this.bookTitle,
  });

  final int id;
  final int seriesId;
  final String title;

  /// Position in the WHOLE series (Bala 1–7, Ayodhya 8–14 …), which is what the
  /// server numbers and what the listener sees. Not the number inside the book.
  final int indexNo;
  final double durationS;
  final int sizeBytes;

  /// The kanda/parva this chapter belongs to. Null only on payloads from before
  /// books existed.
  final int? bookId;
  final String? bookTitle;

  /// Where this chapter's art lives in the offline cache: its kanda/parva when it
  /// has one, else the series. Art follows the thing being played, not the shelf.
  String get artKey => bookId == null ? 's$seriesId' : 'b$bookId';

  /// The kanda/parva cover for this chapter, or null when the series has no books.
  /// Built from the id alone so the player needs no catalogue loaded.
  Uri? bookCoverUri(String baseUrl) {
    final id = bookId;
    if (id == null) return null;
    return Uri.parse('$baseUrl/catalog/books/$id/cover');
  }

  factory Item.fromJson(Map<String, dynamic> j) => Item(
    id: _ii(j['id']),
    seriesId: _ii(j['series_id']),
    title: (j['title'] as String?) ?? '',
    indexNo: _ii(j['index_no']),
    durationS: _dd(j['duration_s']),
    sizeBytes: _ii(j['size_bytes']),
    bookId: j['book_id'] == null ? null : _ii(j['book_id']),
    bookTitle: j['book_title'] as String?,
  );
}

/// A kanda of the Ramayanam, a parva of the Mahabharatam — the level between a
/// series and its chapters, which the catalogue used to flatten into series.
class Book {
  const Book({
    required this.id,
    required this.seriesId,
    required this.title,
    required this.sortOrder,
    required this.itemCount,
    required this.durationS,
    required this.coverUrl,
  });

  final int id;
  final int seriesId;
  final String title;
  final int sortOrder;
  final int itemCount;
  final double durationS;
  final String? coverUrl;

  Uri? coverUri(String baseUrl) {
    final raw = coverUrl;
    if (raw == null || raw.isEmpty) return null;
    final u = Uri.tryParse(raw);
    if (u == null) return null;
    if (u.hasScheme) return u;
    return Uri.parse('$baseUrl${raw.startsWith('/') ? '' : '/'}$raw');
  }

  factory Book.fromJson(Map<String, dynamic> j) => Book(
    id: _ii(j['id']),
    seriesId: _ii(j['series_id']),
    title: (j['title'] as String?) ?? '',
    sortOrder: _ii(j['sort_order']),
    itemCount: _ii(j['item_count']),
    durationS: _dd(j['duration_s']),
    coverUrl: j['cover_url'] as String?,
  );
}

class SeriesDetail {
  const SeriesDetail({required this.series, required this.items, this.books = const []});

  final Series series;
  final List<Item> items;

  /// The kanda/parva divisions, in recitation order. Empty on payloads from
  /// before books existed — every screen must tolerate that.
  final List<Book> books;

  factory SeriesDetail.fromJson(Map<String, dynamic> j) => SeriesDetail(
    series: Series.fromJson(j['series'] as Map<String, dynamic>),
    books: ((j['books'] as List<dynamic>?) ?? const [])
        .map((e) => Book.fromJson(e as Map<String, dynamic>))
        .toList(),
    // Chapter order is the app's contract with the listener: always sort by
    // index_no, whatever order the server (or a cache) happened to hand back.
    items:
        ((j['items'] as List<dynamic>?) ?? const [])
            .map((e) => Item.fromJson(e as Map<String, dynamic>))
            .toList()
          ..sort((a, b) {
            final c = a.indexNo.compareTo(b.indexNo);
            return c != 0 ? c : a.id.compareTo(b.id);
          }),
  );
}

/// A resume position, already joined with the item and its series title by
/// `GET /progress`, so "Continue listening" needs exactly one request.
class Resume {
  const Resume({
    required this.itemId,
    required this.positionS,
    required this.updatedAt,
    required this.item,
    required this.seriesTitle,
    this.finishedFlag = false,
    this.upNext = false,
  });

  final int itemId;
  final double positionS;
  final DateTime updatedAt;
  final Item item;
  final String seriesTitle;

  /// The server's verdict, authoritative when present.
  final bool finishedFlag;

  /// Not a resume point: the chapter that FOLLOWS the one just finished, from
  /// `/progress/continue`. Finishing Bala Kanda 5 puts Bala Kanda 6 here at 0:00
  /// rather than dropping the series out of Continue listening.
  final bool upNext;

  double get fraction {
    if (item.durationS <= 0) return 0;
    return (positionS / item.durationS).clamp(0.0, 1.0);
  }

  /// A position within 20 s of the end is a finished chapter, not a resume
  /// point. The web client records exactly `duration` when a chapter ends, so
  /// these exist in the database — and resuming one plays silence.
  bool get finished =>
      finishedFlag || (item.durationS > 0 && positionS >= item.durationS - 20);

  Resume copyWith({double? positionS, bool? finishedFlag}) => Resume(
    itemId: itemId,
    positionS: positionS ?? this.positionS,
    updatedAt: DateTime.now(),
    item: item,
    seriesTitle: seriesTitle,
    finishedFlag: finishedFlag ?? this.finishedFlag,
    upNext: upNext,
  );

  factory Resume.fromJson(Map<String, dynamic> j) => Resume(
    itemId: _ii(j['item_id']),
    positionS: _dd(j['position_s']),
    updatedAt:
        DateTime.tryParse((j['updated_at'] as String?) ?? '')?.toLocal() ??
        DateTime.now(),
    item: Item.fromJson(j['item'] as Map<String, dynamic>),
    seriesTitle: (j['series_title'] as String?) ?? '',
    finishedFlag: j['finished'] == true,
    upNext: j['up_next'] == true,
  );
}

class MyRequest {
  const MyRequest({
    required this.id,
    required this.title,
    required this.notes,
    required this.status,
    required this.resolvedItemId,
    required this.createdAt,
  });

  final int id;
  final String title;
  final String notes;
  final String status;
  final int? resolvedItemId;
  final DateTime createdAt;

  factory MyRequest.fromJson(Map<String, dynamic> j) => MyRequest(
    id: _ii(j['id']),
    title: (j['title'] as String?) ?? '',
    notes: (j['notes'] as String?) ?? '',
    status: (j['status'] as String?) ?? 'open',
    resolvedItemId: _i(j['resolved_item_id']),
    createdAt:
        DateTime.tryParse((j['created_at'] as String?) ?? '')?.toLocal() ??
        DateTime.now(),
  );
}

/// Something already downloaded, kept in preferences so the download list
/// survives a restart without a database.
class OfflineItem {
  const OfflineItem({
    required this.itemId,
    required this.seriesId,
    required this.title,
    required this.seriesTitle,
    required this.path,
    required this.bytes,
    required this.at,
    this.bookId,
  });

  final int itemId;
  final int seriesId;

  /// The kanda/parva, kept so a downloaded chapter can still find its own cover
  /// with no network and no catalogue. Null on downloads made before books.
  final int? bookId;

  String get artKey => bookId == null ? 's$seriesId' : 'b$bookId';

  Uri? bookCoverUri(String baseUrl) => bookId == null
      ? null
      : Uri.parse('$baseUrl/catalog/books/$bookId/cover');
  final String title;
  final String seriesTitle;
  final String path;
  final int bytes;
  final DateTime at;

  factory OfflineItem.fromJson(Map<String, dynamic> j) => OfflineItem(
    itemId: _ii(j['item_id']),
    seriesId: _ii(j['series_id']),
    title: (j['title'] as String?) ?? '',
    seriesTitle: (j['series_title'] as String?) ?? '',
    path: (j['path'] as String?) ?? '',
    bytes: _ii(j['bytes']),
    at: DateTime.tryParse((j['at'] as String?) ?? '') ?? DateTime.now(),
    bookId: j['book_id'] == null ? null : _ii(j['book_id']),
  );

  Map<String, dynamic> toJson() => {
    'item_id': itemId,
    'series_id': seriesId,
    'title': title,
    'series_title': seriesTitle,
    'path': path,
    'bytes': bytes,
    'at': at.toIso8601String(),
    'book_id': bookId,
  };
}
