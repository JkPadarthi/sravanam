import 'package:material_ui/material_ui.dart';

import '../library_view.dart';
import '../models.dart';
import '../scope.dart';
import '../strings.dart';
import '../telugu_titles.dart';
import '../theme.dart';
import '../widgets.dart';
import 'series_screen.dart';

/// Catalogue browser: chips filter (all / in progress / by category), free-text
/// search, and an explicit sort. Rows rather than a grid, because each row has
/// to carry where the listener stopped — the same shape the web client uses.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final _controller = TextEditingController();
  String _query = '';

  /// '' = everything, [kInProgressFilter] = only started series, otherwise a
  /// category name exactly as the API reports it.
  String _filter = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickSort(LibrarySort current) async {
    final state = AppScope.read(context);
    final p = Pal.of(context);
    final s = context.s;

    final chosen = await showModalBottomSheet<LibrarySort>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(s('sort'), style: T.display(16, color: p.ink, wght: 640)),
              ),
            ),
            for (final option in LibrarySort.values)
              ListTile(
                title: Text(_sortLabel(s, option)),
                trailing: option == current
                    ? Icon(Icons.check, color: p.accent)
                    : null,
                onTap: () => Navigator.of(context).pop(option),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (chosen != null) await state.setLibrarySort(chosen);
  }

  static String _sortLabel(S s, LibrarySort sort) => switch (sort) {
    LibrarySort.traditional => s('sortTraditional'),
    LibrarySort.az => s('sortAz'),
    LibrarySort.episodes => s('sortEpisodes'),
    LibrarySort.duration => s('sortDuration'),
    LibrarySort.recent => s('sortRecent'),
  };

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;

    final latest = LibraryView.latestPerSeries(state.resume);
    final categories = LibraryView.categories(state.series);

    // A category can vanish from the catalogue while it is selected.
    final filter =
        _filter.isNotEmpty &&
            _filter != kInProgressFilter &&
            !categories.contains(_filter)
        ? ''
        : _filter;

    final list = LibraryView.apply(
      series: state.series,
      query: _query,
      filter: filter,
      sort: state.librarySort,
      latest: latest,
    );

    final narrowed = filter.isNotEmpty || _query.trim().isNotEmpty;

    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(
                        s('library'),
                        style: T.display(24, color: p.ink, wght: 650, spacing: -0.5),
                      ),
                    ),
                    Text(
                      '${state.series.length}',
                      style: T.num(14, color: p.ink3, wght: 600),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _controller,
                  onChanged: (v) => setState(() => _query = v),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: s('searchHint'),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 12,
                    ),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _controller.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // Filter chips: everything, what is already started, then each category.
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              Pill(
                label: s('allFilter'),
                active: filter.isEmpty,
                onTap: () => setState(() => _filter = ''),
              ),
              const SizedBox(width: 8),
              Pill(
                label: s('inProgress'),
                icon: Icons.play_circle_outline,
                active: filter == kInProgressFilter,
                onTap: () => setState(() => _filter = kInProgressFilter),
              ),
              for (final category in categories) ...[
                const SizedBox(width: 8),
                Pill(
                  label: LibraryView.categoryLabel(category),
                  active: filter == category,
                  onTap: () => setState(() => _filter = category),
                ),
              ],
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${list.length} ${s('seriesWord')}',
                  style: T.body(12, color: p.ink3),
                ),
              ),
              Pill(
                label: _sortLabel(s, state.librarySort),
                icon: Icons.sort,
                onTap: () => _pickSort(state.librarySort),
              ),
            ],
          ),
        ),

        Expanded(
          child: RefreshIndicator(
            color: p.accent,
            backgroundColor: p.surface,
            onRefresh: state.loadLibrary,
            child: list.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 32),
                      EmptyState(
                        message: _query.isNotEmpty
                            ? s('nothingMatches')
                            : filter == kInProgressFilter
                            ? s('noContinue')
                            : s('noSeries'),
                        icon: _query.isNotEmpty
                            ? Icons.search_off
                            : Icons.library_books_outlined,
                        action: narrowed
                            ? OutlinedButton(
                                onPressed: () {
                                  _controller.clear();
                                  setState(() {
                                    _query = '';
                                    _filter = '';
                                  });
                                },
                                child: Text(s('allFilter')),
                              )
                            : null,
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => Divider(
                      color: p.line,
                      height: 1,
                      indent: 92,
                      endIndent: 20,
                    ),
                    itemBuilder: (context, index) {
                      final series = list[index];
                      return _SeriesRow(
                        series: series,
                        resume: latest[series.id],
                        baseUrl: state.baseUrl,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => SeriesScreen(seriesId: series.id),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class _SeriesRow extends StatelessWidget {
  const _SeriesRow({
    required this.series,
    required this.resume,
    required this.baseUrl,
    required this.onTap,
  });

  final Series series;
  final Resume? resume;
  final String baseUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;
    final progress = resume;
    final fraction = progress?.fraction ?? 0;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 14, 10),
        child: Row(
          children: [
            Cover(series: series, baseUrl: baseUrl, size: 60, radius: 13),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    seriesTitle(series.title, s.lang),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: T.display(
                      14.5,
                      color: p.ink,
                      wght: 600,
                      spacing: -0.2,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${episodeCount(s, series.itemCount)} · '
                    '${humanDuration(series.durationS, s)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.body(11.5, color: p.ink3),
                  ),
                  const SizedBox(height: 7),
                  if (progress == null)
                    // Unstarted rows carry no bar — the web client does the
                    // same, and a "Play" label on 20 rows is just noise.
                    const SizedBox(height: 3)
                  else
                    Row(
                      children: [
                        Expanded(child: ProgressLine(value: fraction, height: 2.5)),
                        const SizedBox(width: 9),
                        Text(
                          '${(fraction * 100).round()}%',
                          style: T.num(10.5, color: p.ink3, wght: 500),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right, size: 20, color: p.ink3),
          ],
        ),
      ),
    );
  }
}
