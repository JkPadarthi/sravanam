import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'downloads.dart';
import 'models.dart';
import 'scope.dart';
import 'screens/player_screen.dart';
import 'strings.dart';
import 'telugu_titles.dart';

/// Start playing one item inside a series.
Future<void> playItem(
  BuildContext context, {
  required Series series,
  required List<Item> items,
  required int index,
  double startAt = 0,
}) async {
  final state = AppScope.read(context);
  try {
    await state.playback.openSeries(
      series: series,
      items: items,
      index: index,
      startAt: startAt,
    );
    if (context.mounted) await openPlayer(context);
  } on ApiException catch (e) {
    if (context.mounted) showSnack(context, e.friendlyIn(context.s));
  } on Exception catch (first) {
    // A header'd stream was refused. Retry the same episode over a signed link
    // — a different transport for the same bytes — and say exactly what both
    // attempts said. Guessing twice already cost this project two builds.
    try {
      await state.playback.openSeriesViaSignedLinks(
        series: series,
        items: items,
        index: index.clamp(0, items.length - 1),
        startAt: startAt,
      );
      if (context.mounted) {
        showSnack(context, 'Started with a signed link (header request refused).');
        await openPlayer(context);
      }
    } on Exception catch (second) {
      if (context.mounted) {
        showSnack(context, 'Playback failed · ${_short(first)} · signed: ${_short(second)}');
      }
    }
  }
}

String _short(Object e) {
  final text = e.toString().split('\n').join(' ').replaceAll('  ', ' ').trim();
  return text.length > 130 ? '${text.substring(0, 130)}…' : text;
}

/// Resume a row from "Continue listening": needs the series list, which the
/// resume payload does not embed.
Future<void> playResume(BuildContext context, Resume resume) async {
  final state = AppScope.read(context);
  try {
    final detail = await state.loadSeries(resume.item.seriesId);
    var index = detail.items.indexWhere((i) => i.id == resume.itemId);
    if (index < 0) index = 0;
    await state.playback.openSeries(
      series: detail.series,
      items: detail.items,
      index: index,
      startAt: resume.positionS,
    );
    if (context.mounted) await openPlayer(context);
  } on ApiException catch (e) {
    if (context.mounted) showSnack(context, e.friendlyIn(context.s));
  } on Object catch (e) {
    // A card tap that dies silently is the worst outcome: play the one chapter
    // we already hold, in a queue of its own, and say what happened.
    final series = state.seriesOf(resume.item.seriesId);
    try {
      if (series != null) {
        await state.playback.playSingle(
          series: series,
          item: resume.item,
          startAt: resume.positionS,
        );
        if (context.mounted) await openPlayer(context);
        return;
      }
    } on Object {
      // fall through to the message
    }
    if (context.mounted) showSnack(context, 'Could not resume: $e');
  }
}

/// Play an episode that lives on the phone.
Future<void> playOffline(BuildContext context, OfflineItem offline) async {
  final state = AppScope.read(context);
  final series =
      state.seriesOf(offline.seriesId) ??
      Series(
        id: offline.seriesId,
        title: offline.seriesTitle,
        speaker: '',
        category: '',
        description: null,
        itemCount: 1,
        durationS: 0,
        coverUrl: null,
      );
  final item = Item(
    id: offline.itemId,
    seriesId: offline.seriesId,
    title: offline.title,
    indexNo: 0,
    durationS: 0,
    sizeBytes: offline.bytes,
  );
  await state.playback.openSeries(series: series, items: [item], index: 0);
  if (context.mounted) await openPlayer(context);
}

/// Download an episode, reporting progress and failure where the user is looking.
Future<void> downloadItem(BuildContext context, {required Series series, required Item item}) async {
  final state = AppScope.read(context);
  try {
    await state.downloads.download(
      item: item,
      series: series,
      uri: state.api.downloadUri(item.id),
      headers: state.api.freshMediaHeaders,
      onUnauthorized: state.api.recoverFromUnauthorized,
    );
    if (context.mounted) showSnack(context, '${itemTitle(item.title, state.lang)} — downloaded');
  } on DownloadCancelled {
    // The listener asked for it; a "failed" snack would be wrong.
  } on ApiException catch (e) {
    if (context.mounted) showSnack(context, e.friendlyIn(context.s));
  } on Exception {
    if (context.mounted) showSnack(context, 'Download failed. Try again.');
  }
}

/// Pulls down every chapter of a series — the whole kanda or parvam.
Future<void> downloadWholeSeries(
  BuildContext context, {
  required Series series,
  required List<Item> items,
}) async {
  final state = AppScope.read(context);
  final pending = state.downloads.pendingBytes(items);
  final total = items.fold<int>(0, (a, i) => a + i.sizeBytes);

  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.s('downloadAll')),
      content: Text(
        '${items.length} chapters · ${humanSize(total)}\n'
        '${humanSize(pending)} still to download.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.s('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(context.s('downloadAll')),
        ),
      ],
    ),
  );
  if (go != true) return;

  await state.downloads.downloadSeries(
    series: series,
    items: items,
    uriFor: (id) => state.api.downloadUri(id),
    headers: state.api.freshMediaHeaders,
    onUnauthorized: state.api.recoverFromUnauthorized,
  );
  if (context.mounted) {
    final done = state.downloads.downloadedCount(items);
    showSnack(context, '${context.s('partialDownloaded')}: $done / ${items.length}');
  }
}

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 3)));
}
