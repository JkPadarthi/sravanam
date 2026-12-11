import 'epic_order.dart';
import 'models.dart';

/// How the library is ordered. Everything is derived from fields the API
/// already returns — no extra requests.
enum LibrarySort {
  /// Recitation order: parvas and kandas as the texts have them. The default,
  /// because A–Z turns a Mahabharatam into alphabet soup.
  traditional,
  az,
  episodes,
  duration,
  recent,
}

/// A filter sentinel: a real category is never named this.
const String kInProgressFilter = '_progress';

/// The rows that belong in "Continue listening".
///
/// A chapter counts only if it was actually started and is not finished. The
/// rail used to render `state.resume` whole, gated by a single "is anything
/// unfinished" test — so a chapter finished on the website, on another phone,
/// or by tapping the tick stayed in the rail showing "0s left".
///
/// Mirrors the web rule in `web/app.js` (`resumeList`): `position_s > 5` and
/// `!isFinished(p)`.
List<Resume> continueItems(List<Resume> rows) => [
  for (final r in rows)
    if (!r.finished && r.positionS > 5) r,
];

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
      case LibrarySort.traditional:
        // Category first (in catalogue order), then the epic's own sequence.
        final categoryOrder = <String, int>{};
        var next = 0;
        for (final s in series) {
          categoryOrder.putIfAbsent(s.category, () => next++);
        }
        filtered.sort((a, b) {
          final ca = categoryOrder[a.category] ?? 999;
          final cb = categoryOrder[b.category] ?? 999;
          if (ca != cb) return ca.compareTo(cb);
          return compareEpic(a.category, a.title, b.category, b.title);
        });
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
