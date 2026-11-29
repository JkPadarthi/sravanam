import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'downloads.dart';
import 'strings.dart';
import 'telugu_titles.dart';

/// What the download notification should say. Pure data, so the wording can be
/// tested without a device.
class DownloadNotice {
  const DownloadNotice({required this.title, required this.text, required this.progress});

  final String title;
  final String text;

  /// 0..99, or -1 for an indeterminate bar.
  final int progress;
}

/// The one aggregate line for everything in flight, or null when nothing is.
///
/// During a series sweep the title counts the sweep ("3 of 12"), because that
/// is the number the listener is waiting on; otherwise it counts open files.
/// Bytes and percentage are always the chapters actually on the wire.
DownloadNotice? describeDownloads(
  List<ActiveDownload> active, {
  required bool bulkRunning,
  required int bulkDone,
  required int bulkTotal,
  required Lang lang,
}) {
  final sweeping = bulkRunning && bulkTotal > 0;
  if (active.isEmpty && !sweeping) return null;

  final s = S(lang);
  final title = sweeping
      ? s('dlNoticeSweep')
            .replaceAll('{n}', '${math.min(bulkDone + 1, bulkTotal)}')
            .replaceAll('{m}', '$bulkTotal')
      : active.length == 1
      ? s('dlNoticeOne')
      : s('dlNoticeMany').replaceAll('{n}', '${active.length}');

  var received = 0;
  var total = 0;
  var sizesKnown = active.isNotEmpty;
  for (final a in active) {
    received += a.receivedBytes;
    total += a.totalBytes;
    if (a.totalBytes <= 0) sizesKnown = false;
  }

  // Floored and capped like ActiveDownload.fraction: 100% is earned by the
  // rename, not by the last byte.
  final percent = sizesKnown ? math.min(99, received * 100 ~/ total) : -1;

  final parts = <String>[
    if (active.isNotEmpty) seriesTitle(active.first.seriesTitle, lang),
    if (percent >= 0) '$percent%',
    if (active.isNotEmpty)
      sizesKnown ? '${humanSize(received)} / ${humanSize(total)}' : humanSize(received),
  ]..removeWhere((p) => p.isEmpty);

  return DownloadNotice(title: title, text: parts.join(' · '), progress: percent);
}

/// Mirrors [DownloadStore] into the Android notification shade.
///
/// The store already throttles itself to a few updates a second; a
/// notification needs less than that, and Android rate-limits apps that post
/// faster, so this sends at most one update a second plus one trailing update
/// so the last state is never lost.
class DownloadNotifier {
  DownloadNotifier(this._store, {required this.langOf, MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('sravanam/downloads');

  final DownloadStore _store;
  // Read on every send rather than captured once, so a language switch
  // mid-download shows up on the next update.
  final Lang Function() langOf;
  final MethodChannel _channel;

  static const Duration _every = Duration(seconds: 1);

  final Stopwatch _sinceSend = Stopwatch();
  Timer? _pending;
  bool _showing = false;

  void start() => _store.addListener(_onChange);

  void stop() {
    _store.removeListener(_onChange);
    _pending?.cancel();
    _pending = null;
    if (_showing) _clear();
  }

  DownloadNotice? _describe() => describeDownloads(
    _store.active,
    bulkRunning: _store.bulkSeriesId != null,
    bulkDone: _store.bulkDone,
    bulkTotal: _store.bulkTotal,
    lang: langOf(),
  );

  /// Re-post with the current wording. The store does not change when the
  /// language does, so nothing else would prompt a resend; going through the
  /// throttle keeps a burst of switches under Android's rate limit.
  void refresh() => _onChange();

  void _onChange() {
    if (_describe() == null) {
      // Finished or cancelled: clear now, not a second from now.
      _pending?.cancel();
      _pending = null;
      if (_showing) _clear();
      return;
    }
    // A trailing send is already booked; it will read the state as it is then.
    if (_pending != null) return;
    final wait = _every - _sinceSend.elapsed;
    if (!_showing || wait <= Duration.zero) {
      _send();
    } else {
      _pending = Timer(wait, () {
        _pending = null;
        _send();
      });
    }
  }

  void _send() {
    final notice = _describe();
    if (notice == null) {
      if (_showing) _clear();
      return;
    }
    _showing = true;
    _sinceSend
      ..reset()
      ..start();
    unawaited(
      _invoke('update', {
        'title': notice.title,
        'text': notice.text,
        'progress': notice.progress,
        'ongoing': true,
      }),
    );
  }

  void _clear() {
    _showing = false;
    unawaited(_invoke('clear'));
  }

  Future<void> _invoke(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Tests, desktop, iOS: no native side, and no notification to miss.
    } on PlatformException {
      // A notification that failed to post must never fail a download.
    }
  }
}
