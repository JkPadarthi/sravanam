import 'package:material_ui/material_ui.dart';

import '../actions.dart';
import '../downloads.dart';
import '../models.dart';
import '../scope.dart';
import '../strings.dart';
import '../telugu_titles.dart';
import '../theme.dart';
import '../widgets.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;
    final items = state.downloads.items;
    final active = state.downloads.active;
    final bulkSeriesId = state.downloads.bulkSeriesId;
    // A sweep is briefly between chapters with nothing on the wire; keep the
    // section up rather than flicker it away.
    final inFlight = active.isNotEmpty || bulkSeriesId != null;

    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s('downloads'),
                        style: T.display(24, color: p.ink, wght: 650, spacing: -0.5),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        items.isEmpty
                            ? s('storage')
                            : '${items.length} · ${humanSize(state.downloads.bytes)}',
                        style: T.body(12.5, color: p.ink3),
                      ),
                    ],
                  ),
                ),
                if (items.isNotEmpty)
                  IconButton(
                    tooltip: s('clearDownloads'),
                    icon: const Icon(Icons.delete_sweep_outlined, size: 21),
                    onPressed: () => _confirmClear(context),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: items.isEmpty && !inFlight
              ? ListView(
                  children: [
                    const SizedBox(height: 30),
                    EmptyState(
                      message: '${s('downloads')} — ${s('offline')}',
                      icon: Icons.download_outlined,
                    ),
                  ],
                )
              : CustomScrollView(
                  slivers: [
                    if (inFlight) ...[
                      SliverToBoxAdapter(child: SectionTitle(s('downloading'))),
                      if (bulkSeriesId != null)
                        SliverToBoxAdapter(child: _BulkLine(seriesId: bulkSeriesId)),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: SliverList.separated(
                          itemCount: active.length,
                          separatorBuilder: (_, _) => Divider(color: p.line, height: 1),
                          itemBuilder: (context, index) =>
                              _ActiveRow(download: active[index]),
                        ),
                      ),
                      if (items.isNotEmpty)
                        SliverToBoxAdapter(child: SectionTitle(s('downloaded'))),
                    ],
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(16, inFlight ? 0 : 4, 16, 24),
                      sliver: SliverList.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => Divider(color: p.line, height: 1),
                        itemBuilder: (context, index) {
                          final offline = items[index];
                          final series = state.seriesOf(offline.seriesId);
                          return _OfflineRow(offline: offline, series: series);
                        },
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final state = AppScope.read(context);
    final s = context.s;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s('clearDownloads')),
        content: Text(s('clearDownloadsBody')),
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
    if (ok == true) await state.downloads.clear();
  }
}

class _OfflineRow extends StatelessWidget {
  const _OfflineRow({required this.offline, required this.series});

  final OfflineItem offline;
  final Series? series;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;
    final isCurrent = state.playback.current?.id == offline.itemId;

    return InkWell(
      onTap: () => playOffline(context, offline),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            _Thumb(series: series),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    itemTitle(offline.title, state.lang),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.body(
                      14,
                      color: isCurrent ? p.accentText : p.ink,
                      wght: 520,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${seriesTitle(offline.seriesTitle, state.lang)} · ${humanSize(offline.bytes)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.body(11.5, color: p.ink3),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: () => state.downloads.remove(offline.itemId),
              tooltip: s('removeDownload'),
              icon: Icon(Icons.delete_outline, size: 19, color: p.ink3),
            ),
          ],
        ),
      ),
    );
  }
}

/// A chapter still on the wire: same row shape as a finished one, with the
/// bar and byte count where the size line goes, and cancel where remove goes.
class _ActiveRow extends StatelessWidget {
  const _ActiveRow({required this.download});

  final ActiveDownload download;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;
    final d = download;
    final fraction = d.fraction;
    final bytes = d.totalBytes > 0
        ? '${humanSize(d.receivedBytes)} / ${humanSize(d.totalBytes)}'
        : humanSize(d.receivedBytes);
    final detail = fraction == null ? bytes : '$bytes · ${(fraction * 100).floor()}%';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Row(
        children: [
          _Thumb(series: state.seriesOf(d.seriesId)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  itemTitle(d.title, state.lang),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.body(14, color: p.ink, wght: 520),
                ),
                const SizedBox(height: 2),
                Text(
                  seriesTitle(d.seriesTitle, state.lang),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.body(11.5, color: p.ink3),
                ),
                const SizedBox(height: 7),
                ProgressLine(value: fraction),
                const SizedBox(height: 5),
                Text(detail, style: T.num(11, color: p.ink3, wght: 500)),
              ],
            ),
          ),
          IconButton(
            onPressed: () => state.downloads.cancel(d.itemId),
            tooltip: s('cancel'),
            icon: Icon(Icons.close_rounded, size: 19, color: p.ink3),
          ),
        ],
      ),
    );
  }
}

/// The whole-series sweep, in the same card the series screen uses for it, so
/// it can be watched and stopped without going back to that series.
class _BulkLine extends StatelessWidget {
  const _BulkLine({required this.seriesId});

  final int seriesId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;
    final downloads = state.downloads;
    final english = state.seriesOf(seriesId)?.title;
    final title = english == null ? null : seriesTitle(english, state.lang);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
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
                Icon(Icons.download_for_offline_outlined, size: 19, color: p.ink2),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${s('downloadingAll')} ${downloads.bulkDone}/${downloads.bulkTotal}',
                        style: T.body(13, color: p.ink, wght: 560),
                      ),
                      if (title != null)
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.body(11.5, color: p.ink3),
                        ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: downloads.cancelBulk,
                  child: Text(s('cancelBulk')),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ProgressLine(value: downloads.bulkProgress, height: 4),
          ],
        ),
      ),
    );
  }
}

/// Cover art, or a plain tile when the series is not in the loaded catalogue
/// (offline launch, or a series since removed from the library).
class _Thumb extends StatelessWidget {
  const _Thumb({required this.series});

  final Series? series;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = series;
    if (s != null) {
      return Cover(series: s, baseUrl: state.baseUrl, size: 52, radius: 11);
    }
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(11)),
      child: Icon(Icons.audiotrack, color: p.ink3, size: 20),
    );
  }
}
