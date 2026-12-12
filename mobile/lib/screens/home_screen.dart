import 'package:material_ui/material_ui.dart';

import '../actions.dart';
import '../config.dart';
import '../library_view.dart';
import '../models.dart';
import '../scope.dart';
import '../series_card.dart';
import '../strings.dart';
import '../telugu_titles.dart';
import '../theme.dart';
import '../widgets.dart';
import 'series_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;

    final ordered = LibraryView.apply(
      series: state.series,
      query: '',
      filter: '',
      sort: LibrarySort.traditional,
      latest: const {},
    );

    final greeting = state.user?.name.isNotEmpty == true
        ? state.user!.name.split(' ').first
        : '';

    // The server decides what "continue" means: the resume point of each series
    // in progress, or the chapter after the one just finished. Filter again
    // only to guarantee a finished row can never be rendered.
    final cont = continueItems(state.continueRows);

    return RefreshIndicator(
      color: p.accent,
      backgroundColor: p.surface,
      onRefresh: state.loadLibrary,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 4),
                child: Row(
                  children: [
                    Image.asset(
                      'assets/icon.png',
                      width: 38,
                      height: 38,
                      filterQuality: FilterQuality.medium,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            greeting.isEmpty
                                ? Config.appName
                                : '${Config.appName} · $greeting',
                            style: T.display(17, color: p.ink, wght: 650, spacing: -0.3),
                          ),
                          Text(
                            s('tagline'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: T.body(11.5, color: p.ink3),
                          ),
                        ],
                      ),
                    ),
                    _Avatar(
                      initial: state.user?.initial ?? '?',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const SettingsScreen()),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          if (state.libraryError != null)
            SliverToBoxAdapter(
              child: ErrorNote(
                message: state.libraryError!,
                onRetry: state.loadLibrary,
                retryLabel: s('retry'),
              ),
            ),

          if (state.loadingLibrary && state.series.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),

          if (cont.isNotEmpty) ...[
            SliverToBoxAdapter(child: SectionTitle(s('continueListening'))),
            SliverToBoxAdapter(child: _ResumeRail(items: cont)),
          ],

          if (state.series.isEmpty && !state.loadingLibrary)
            SliverToBoxAdapter(
              child: EmptyState(
                message: s('noSeries'),
                icon: Icons.library_books_outlined,
                action: OutlinedButton(
                  onPressed: state.loadLibrary,
                  child: Text(s('retry')),
                ),
              ),
            )
          else
            // Home is a shelf of epics: one section per series, its books as
            // tiles. A kanda is not a series, so it must not read like one.
            ...ordered.expand((series) {
              final books = state.books
                  .where((b) => b.seriesId == series.id)
                  .toList()
                ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
              return <Widget>[
                SliverToBoxAdapter(
                  child: SectionTitle(seriesTitle(series.title, state.lang)),
                ),
                SliverToBoxAdapter(
                  child: books.isEmpty
                      ? _SeriesOnlyCard(series: series)
                      : _BookRail(series: series, books: books),
                ),
              ];
            }),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.initial, required this.onTap});

  final String initial;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Semantics(
      button: true,
      label: context.s('a11yAvatar'),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: p.surface2,
            shape: BoxShape.circle,
            border: Border.all(color: p.lineStrong),
          ),
          alignment: Alignment.center,
          child: Text(initial, style: T.display(15, color: p.ink, wght: 600)),
        ),
      ),
    );
  }
}

class _ResumeRail extends StatelessWidget {
  const _ResumeRail({required this.items});

  final List<Resume> items;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);

    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final resume = items[index];
          final series = state.seriesOf(resume.item.seriesId);
          return SizedBox(
            width: 268,
            child: Material(
              color: p.surface,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => playResume(context, resume),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.line),
                  ),
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      if (series != null)
                        Cover(
                          series: series,
                          baseUrl: state.baseUrl,
                          size: 62,
                          radius: 12,
                          // The listener is in one kanda — show that kanda's art.
                          uriOverride:
                              state.bookOf(resume.item)?.coverUri(state.baseUrl),
                        )
                      else
                        Container(
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(
                            color: p.surface2,
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              itemTitle(resume.item.title, state.lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: T.body(13.5, color: p.ink, wght: 560),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              seriesTitle(resume.seriesTitle, state.lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: T.body(11.5, color: p.ink3),
                            ),
                            const SizedBox(height: 8),
                            ProgressLine(value: resume.fraction, height: 2.5),
                            const SizedBox(height: 5),
                            Text(
                              resume.upNext
                                  ? context.s('upNext')
                                  : '${clock(resume.positionS)} / ${clock(resume.item.durationS)}',
                              style: resume.upNext
                                  ? T.body(10.5, color: p.accentText, wght: 600)
                                  : T.num(10.5, color: p.ink3, wght: 500),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
                        child: Icon(Icons.play_arrow_rounded, color: p.accentInk, size: 22),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The books of one series, side by side — a kanda tile opens that kanda.
class _BookRail extends StatelessWidget {
  const _BookRail({required this.series, required this.books});

  final Series series;
  final List<Book> books;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 206,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
        itemCount: books.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) => _BookCard(series: series, book: books[i]),
      ),
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({required this.series, required this.book});

  final Series series;
  final Book book;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;
    final uri = book.coverUri(state.baseUrl);

    return SizedBox(
      width: 124,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SeriesScreen(seriesId: series.id, bookId: book.id),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: uri == null
                    ? Container(
                        color: p.surface2,
                        alignment: Alignment.center,
                        child: Text(
                          Config.brandMark,
                          style: T.display(26, color: p.ink3),
                        ),
                      )
                    : Image.network(
                        uri.toString(),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(color: p.surface2),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              seriesTitle(book.title, s.lang),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: T.body(13, color: p.ink, wght: 600),
            ),
            const SizedBox(height: 3),
            Text(
              '${book.itemCount} ${s('episodes')} · ${humanDuration(book.durationS, s)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.body(11, color: p.ink3),
            ),
          ],
        ),
      ),
    );
  }
}

/// A series with no books yet (or from an older payload): keep it one tap away.
class _SeriesOnlyCard extends StatelessWidget {
  const _SeriesOnlyCard({required this.series});

  final Series series;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: SizedBox(
        height: 206,
        child: SeriesCard(
          series: series,
          baseUrl: state.baseUrl,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => SeriesScreen(seriesId: series.id)),
          ),
        ),
      ),
    );
  }
}
