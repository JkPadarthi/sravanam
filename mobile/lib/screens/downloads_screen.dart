import 'package:material_ui/material_ui.dart';

import '../actions.dart';
import '../models.dart';
import '../scope.dart';
import '../strings.dart';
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
                            : '${items.length} · ${_size(state.downloads.bytes)}',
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
          child: items.isEmpty
              ? ListView(
                  children: [
                    const SizedBox(height: 30),
                    EmptyState(
                      message: '${s('downloads')} — ${s('offline')}',
                      icon: Icons.download_outlined,
                    ),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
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
    );
  }

  static String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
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
            if (series != null)
              Cover(series: series!, baseUrl: state.baseUrl, size: 52, radius: 11)
            else
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(Icons.audiotrack, color: p.ink3, size: 20),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    offline.title,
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
                    '${offline.seriesTitle} · ${DownloadsScreen._size(offline.bytes)}',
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
