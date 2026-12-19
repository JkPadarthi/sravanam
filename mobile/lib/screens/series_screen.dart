import 'package:material_ui/material_ui.dart';

import '../actions.dart';
import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import '../scope.dart';
import '../strings.dart';
import '../telugu_titles.dart';
import '../theme.dart';
import '../widgets.dart';

class SeriesScreen extends StatefulWidget {
  const SeriesScreen({super.key, required this.seriesId, this.bookId});

  final int seriesId;

  /// Open on one kanda/parva (Home's book tiles pass this). Null shows the whole
  /// epic, grouped by book.
  final int? bookId;

  @override
  State<SeriesScreen> createState() => _SeriesScreenState();
}

class _SeriesScreenState extends State<SeriesScreen> {
  SeriesDetail? _detail;
  String? _error;
  bool _loading = true;

  /// null = the whole epic; otherwise only that book is listed.
  int? _bookFilter;

  @override
  void initState() {
    super.initState();
    _bookFilter = widget.bookId;
    _load();
  }

  Future<void> _load() async {
    final state = AppScope.read(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await state.loadSeries(widget.seriesId, force: true);
      if (!mounted) return;
      setState(() => _detail = detail);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.friendlyIn(context.s));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Where the header button starts: the earliest chapter that has a resume
  /// position, else chapter one.
  ///
  /// This used to pick whichever episode had the *largest* position, which
  /// dropped the listener into the middle of a series. Listening is sequential:
  /// first chapter still in progress wins.
  int _resumeIndex(AppState state, SeriesDetail detail) {
    for (var i = 0; i < detail.items.length; i++) {
      if (state.positionOf(detail.items[i].id) > 0) return i;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;
    final detail = _detail;

    // One heading per book, then its chapters. Filtering to a single book keeps
    // its heading so the listener still knows which kanda they are in.
    final entries = <Object>[];
    if (detail != null) {
      final books = detail.books.where((b) => _bookFilter == null || b.id == _bookFilter);
      if (detail.books.isEmpty) {
        for (var i = 0; i < detail.items.length; i++) {
          entries.add(_ChapterRef(i));
        }
      } else {
        for (final b in books) {
          entries.add(_BookHeading(b));
          for (var i = 0; i < detail.items.length; i++) {
            if (detail.items[i].bookId == b.id) entries.add(_ChapterRef(i));
          }
        }
      }
    }

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text(
          seriesTitle(detail?.series.title ?? '', s.lang),
          style: T.display(16, color: p.ink, wght: 640),
        ),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh, size: 20),
            tooltip: s('retry'),
          ),
        ],
      ),
      body: _error != null && detail == null
          ? ListView(
              children: [
                ErrorNote(message: _error!, onRetry: _load, retryLabel: s('retry')),
              ],
            )
          : detail == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              color: p.accent,
              backgroundColor: p.surface,
              onRefresh: _load,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 28),
                itemCount: entries.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    final startIndex = _resumeIndex(state, detail);
                    final startPosition = startIndex < detail.items.length
                        ? state.positionOf(detail.items[startIndex].id)
                        : 0.0;
                    return Column(
                      children: [
                        _Header(
                          series: detail.series,
                          baseUrl: state.baseUrl,
                          itemCount: detail.items.length,
                          actionLabel: startPosition > 0 ? s('resume') : s('play'),
                          onPlay: () => playItem(
                            context,
                            series: detail.series,
                            items: detail.items,
                            index: startIndex,
                            startAt: startPosition,
                          ),
                        ),
                        _BulkDownloadBar(
                          series: detail.series,
                          items: detail.items,
                        ),
                        if (detail.books.length > 1)
                          _BookFilter(
                            books: detail.books,
                            selected: _bookFilter,
                            onSelect: (id) => setState(() => _bookFilter = id),
                          ),
                      ],
                    );
                  }
                  final entry = entries[index - 1];
                  if (entry is _BookHeading) {
                    return _BookHeaderRow(
                      book: entry.book,
                      series: detail.series,
                      baseUrl: state.baseUrl,
                    );
                  }
                  final i = (entry as _ChapterRef).index;
                  return _EpisodeRow(
                    item: detail.items[i],
                    series: detail.series,
                    items: detail.items,
                    index: i,
                  );
                },
              ),
            ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.series,
    required this.baseUrl,
    required this.itemCount,
    required this.actionLabel,
    required this.onPlay,
  });

  final Series series;
  final String baseUrl;
  final int itemCount;
  final String actionLabel;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Cover(series: series, baseUrl: baseUrl, size: 124, radius: 20),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      seriesTitle(series.title, s.lang),
                      style: T.display(21, color: p.ink, wght: 650, height: 1.2),
                    ),
                    const SizedBox(height: 6),
                    if (series.speaker.isNotEmpty)
                      Text(
                        series.speaker,
                        style: T.body(13, color: p.accentText, wght: 540),
                      ),
                    const SizedBox(height: 6),
                    Text(
                      '${episodeCount(s, itemCount)} · ${humanDuration(series.durationS, s)}',
                      style: T.body(12.5, color: p.ink3),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (series.description != null && series.description!.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              series.description!.trim(),
              style: T.body(13.5, color: p.ink2, height: 1.5),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              FilledButton.icon(
                onPressed: onPlay,
                icon: const Icon(Icons.play_arrow_rounded, size: 22),
                label: Text(actionLabel),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  episodeCount(s, itemCount),
                  style: T.body(12, color: p.ink3),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Divider(color: p.line, height: 20),
        ],
      ),
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.item,
    required this.series,
    required this.items,
    required this.index,
  });

  final Item item;
  final Series series;
  final List<Item> items;
  final int index;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final playback = state.playback;
    final p = Pal.of(context);

    final position = state.positionOf(item.id);
    final fraction = item.durationS > 0 ? (position / item.durationS).clamp(0.0, 1.0) : 0.0;
    final isCurrent = playback.current?.id == item.id;
    final downloaded = state.downloads.isDownloaded(item.id);
    final downloading = state.downloads.isDownloading(item.id);
    final progress = state.downloads.progressOf(item.id);

    return Material(
      color: isCurrent ? p.surface : Colors.transparent,
      child: InkWell(
        onTap: () => playItem(
          context,
          series: series,
          items: items,
          index: index,
          startAt: position,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: isCurrent
                    ? Icon(
                        playback.isPlaying ? Icons.graphic_eq : Icons.pause,
                        size: 18,
                        color: p.accent,
                      )
                    : Text(
                        '${item.indexNo}',
                        style: T.num(13, color: p.ink3, wght: 600),
                      ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      itemTitle(item.title, state.lang),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: T.body(
                        14.5,
                        color: isCurrent ? p.accentText : p.ink,
                        wght: isCurrent ? 560 : 480,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Text(
                          clock(item.durationS),
                          style: T.num(11.5, color: p.ink3, wght: 500),
                        ),
                        if (position > 0) ...[
                          Text('  ·  ', style: T.body(11, color: p.ink3)),
                          Flexible(
                            child: SizedBox(
                              width: 54,
                              child: ProgressLine(value: fraction, height: 2),
                            ),
                          ),
                        ],
                        if (downloaded) ...[
                          const SizedBox(width: 8),
                          Icon(Icons.offline_pin, size: 13, color: p.good),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // A real toggle beside the row: marking is one tap, pressing the
              // same tick again clears it. Kept out of the InkWell's onTap so it
              // cannot start playback by accident.
              IconButton(
                tooltip: state.isListened(item.id)
                    ? context.s('unmarkListened')
                    : context.s('markListened'),
                visualDensity: VisualDensity.compact,
                onPressed: () => state.toggleListened(item.id),
                icon: Icon(
                  state.isListened(item.id)
                      ? Icons.check_circle
                      : Icons.check_circle_outline,
                  size: 20,
                  color: state.isListened(item.id) ? p.good : p.ink3,
                ),
              ),
              _DownloadButton(
                item: item,
                series: series,
                downloaded: downloaded,
                downloading: downloading,
                progress: progress,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One row for the whole kanda/parvam: how big it is, how much of it is already
/// on the phone, and a single tap to fetch the rest (or cancel mid-way).
class _BulkDownloadBar extends StatelessWidget {
  const _BulkDownloadBar({required this.series, required this.items});

  final Series series;
  final List<Item> items;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;
    final downloads = state.downloads;

    if (items.isEmpty) return const SizedBox.shrink();

    final active = downloads.isBulkActiveFor(series.id);
    final done = downloads.downloadedCount(items);
    final all = done == items.length;
    final pending = downloads.pendingBytes(items);

    final label = active
        ? '${s('downloadingAll')} ${downloads.bulkDone}/${downloads.bulkTotal}'
        : all
        ? s('allDownloaded')
        : '${s('downloadAll')} · ${items.length - done} chapters · ${humanSize(pending)}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: p.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  all
                      ? Icons.offline_pin_rounded
                      : Icons.download_for_offline_outlined,
                  size: 19,
                  color: all ? p.good : p.ink2,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: T.body(13, color: p.ink, wght: 560),
                  ),
                ),
                if (active)
                  TextButton(
                    onPressed: downloads.cancelBulk,
                    child: Text(s('cancelBulk')),
                  )
                else if (all)
                  TextButton(
                    onPressed: () => downloads.removeSeries(items),
                    child: Text(s('remove')),
                  )
                else
                  TextButton(
                    onPressed: () =>
                        downloadWholeSeries(context, series: series, items: items),
                    child: Text(s('downloadAll')),
                  ),
              ],
            ),
            if (active) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: downloads.bulkProgress,
                  minHeight: 4,
                  backgroundColor: p.line,
                  valueColor: AlwaysStoppedAnimation<Color>(p.accent),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DownloadButton extends StatelessWidget {
  const _DownloadButton({
    required this.item,
    required this.series,
    required this.downloaded,
    required this.downloading,
    required this.progress,
  });

  final Item item;
  final Series series;
  final bool downloaded;
  final bool downloading;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    if (downloading) {
      return SizedBox(
        width: 40,
        height: 40,
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 2,
              color: p.accent,
              backgroundColor: p.lineStrong,
            ),
          ),
        ),
      );
    }

    return IconButton(
      onPressed: () {
        if (downloaded) {
          _confirmRemove(context);
        } else {
          downloadItem(context, series: series, item: item);
        }
      },
      tooltip: downloaded ? context.s('removeDownload') : context.s('download'),
      icon: Icon(
        downloaded ? Icons.download_done_rounded : Icons.download_outlined,
        size: 20,
        color: downloaded ? p.good : p.ink3,
      ),
    );
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final state = AppScope.read(context);
    final s = context.s;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s('removeDownload')),
        content: Text(itemTitle(item.title, s.lang)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(s('remove')),
          ),
        ],
      ),
    );
    if (ok == true) await state.downloads.remove(item.id);
  }
}

/// A row in the grouped chapter list: either a book's heading or a chapter.
class _BookHeading {
  const _BookHeading(this.book);
  final Book book;
}

class _ChapterRef {
  const _ChapterRef(this.index);
  final int index;
}

/// The kanda/parva heading: its own art, name, and how much listening it holds.
class _BookHeaderRow extends StatelessWidget {
  const _BookHeaderRow({
    required this.book,
    required this.series,
    required this.baseUrl,
  });

  final Book book;
  final Series series;
  final String baseUrl;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;
    final uri = book.coverUri(baseUrl);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 44,
              height: 44,
              child: uri == null
                  ? Container(color: p.surface2)
                  : Image.network(
                      uri.toString(),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(color: p.surface2),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  seriesTitle(book.title, s.lang),
                  style: T.display(16, color: p.ink, wght: 640),
                ),
                const SizedBox(height: 2),
                Text(
                  '${book.itemCount} ${s('episodes')} · ${humanDuration(book.durationS, s)}',
                  style: T.body(12, color: p.ink3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Chips to jump between books, or see the whole epic.
class _BookFilter extends StatelessWidget {
  const _BookFilter({
    required this.books,
    required this.selected,
    required this.onSelect,
  });

  final List<Book> books;
  final int? selected;
  final ValueChanged<int?> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;
    Widget chip(String label, int? id) {
      final on = selected == id;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: on ? p.accentSoft : p.surface2,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => onSelect(id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(
                label,
                style: T.body(
                  12.5,
                  color: on ? p.accentText : p.ink2,
                  wght: 600,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
        children: [
          chip(s('all'), null),
          for (final b in books) chip(seriesTitle(b.title, s.lang), b.id),
        ],
      ),
    );
  }
}
