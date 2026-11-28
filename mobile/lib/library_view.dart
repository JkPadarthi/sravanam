import 'models.dart';

/// How the library is ordered. Everything is derived from fields the API
/// already returns — no extra requests.
enum LibrarySort { az, episodes, duration, recent }

/// A filter sentinel: a real category is never named this.
const String kInProgressFilter = '_progress';

/// Pure view-model for the library: filter → search → sort.
///
/// Kept out of the widget so the rules can be tested without a phone: the
/// library is the one screen where "why is this order wrong" is a real question.
class LibraryView {
  const LibraryView._();

  /// Categories in catalogue order, first appearance wins.
  static List<String> categories(List<Series> series) {
    final seen = <String>[];
    for (final s in series) {
      if (!seen.contains(s.category)) seen.add(s.category);
    }
    return seen;
  }

  /// `GET /progress` is already most-recent-first, so the first row seen for a
  /// series is the one the listener touched last.
  static Map<int, Resume> latestPerSeries(List<Resume> resume) {
    final out = <int, Resume>{};
    for (final r in resume) {
      if (r.finished) continue; // played to the end: nothing to continue
      out.putIfAbsent(r.item.seriesId, () => r);
    }
    return out;
  }

  static List<Series> apply({
    required List<Series> series,
    required String query,
    required String filter,
    required LibrarySort sort,
    required Map<int, Resume> latest,
  }) {
    final needle = query.trim().toLowerCase();

    final filtered = series.where((s) {
      if (filter == kInProgressFilter) {
        if (!latest.containsKey(s.id)) return false;
      } else if (filter.isNotEmpty && s.category != filter) {
        return false;
      }
      if (needle.isEmpty) return true;
      return s.title.toLowerCase().contains(needle) ||
          s.speaker.toLowerCase().contains(needle) ||
          s.category.toLowerCase().contains(needle);
    }).toList();

    int byTitle(Series a, Series b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase());

    switch (sort) {
      case LibrarySort.az:
        filtered.sort(byTitle);
      case LibrarySort.episodes:
        filtered.sort((a, b) {
          final c = b.itemCount.compareTo(a.itemCount);
          return c != 0 ? c : byTitle(a, b);
        });
      case LibrarySort.duration:
        filtered.sort((a, b) {
          final c = b.durationS.compareTo(a.durationS);
          return c != 0 ? c : byTitle(a, b);
        });
      case LibrarySort.recent:
        filtered.sort((a, b) {
          final ra = latest[a.id];
          final rb = latest[b.id];
          if (ra != null && rb != null) {
            final c = rb.updatedAt.compareTo(ra.updatedAt);
            if (c != 0) return c;
          } else if (ra != null) {
            return -1;
          } else if (rb != null) {
            return 1;
          }
          return byTitle(a, b);
        });
    }

    return filtered;
  }

  /// `Mahabharatam_Chaganti` → `Mahabharatam Chaganti`.
  static String categoryLabel(String category) =>
      category.replaceAll('_', ' ').trim();
}
