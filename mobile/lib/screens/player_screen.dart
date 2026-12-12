import 'package:material_ui/material_ui.dart';

import '../actions.dart';
import '../app_state.dart';
import '../art_backdrop.dart';
import '../native_player.dart';
import '../models.dart';
import '../player.dart';
import '../scope.dart';
import '../strings.dart';
import '../telugu_titles.dart';
import '../theme.dart';
import '../widgets.dart';

Future<void> openPlayer(BuildContext context) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => const PlayerScreen(),
      fullscreenDialog: true,
    ),
  );
}

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  double? _dragValue;

  static const List<double> _speeds = [0.75, 0.9, 1.0, 1.25, 1.5, 1.75, 2.0];

  static const List<(String, Duration?)> _sleepOptions = [
    ('10', Duration(minutes: 10)),
    ('15', Duration(minutes: 15)),
    ('30', Duration(minutes: 30)),
    ('45', Duration(minutes: 45)),
    ('60', Duration(minutes: 60)),
  ];

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final playback = state.playback;
    final p = Pal.of(context);
    final s = context.s;

    final item = playback.current;
    final series = playback.series;

    if (item == null || series == null) {
      return Scaffold(
        appBar: AppBar(leading: const CloseButton()),
        body: EmptyState(message: s('queueEmpty'), icon: Icons.headphones_outlined),
      );
    }

    // The page takes its colour from the playing artwork — the cached copy
    // when the chapter is downloaded, the catalogue cover otherwise.
    // The art of the chapter being heard: its own kanda/parva cover, the cached
    // copy first so downloads keep their art offline, the epic only as a last
    // resort. What is playing is a chapter, not the whole epic.
    final coverUri =
        state.downloads.coverUriOf(item.artKey) ??
        state.downloads.coverUriOf('s${series.id}') ??
        item.bookCoverUri(state.baseUrl) ??
        series.coverUri(state.baseUrl);

    return Scaffold(
      body: ArtBackdrop(
        image: artImageFor(coverUri),
        child: SafeArea(
          child: StreamBuilder<Duration>(
            stream: playback.positionStream,
            builder: (context, snapshot) {
              final duration = playback.duration ?? Duration.zero;
              final position = _dragValue != null
                  ? Duration(milliseconds: _dragValue!.round())
                  : (snapshot.data ?? Duration.zero);
              final maxMs = duration.inMilliseconds.toDouble();
              final valueMs = position.inMilliseconds.toDouble().clamp(
                0.0,
                maxMs <= 0 ? 1.0 : maxMs,
              );

              return Column(
                children: [
                  _TopBar(
                    title: seriesTitle(series.title, s.lang),
                    onClose: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(26, 4, 26, 10),
                      child: Column(
                        children: [
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final side = constraints.maxWidth.clamp(0.0, 320.0);
                              return ClipRRect(
                                borderRadius: BorderRadius.circular(24),
                                child: Cover(
                                  series: series,
                                  baseUrl: state.baseUrl,
                                  size: side,
                                  radius: 24,
                                  uriOverride: item.bookCoverUri(state.baseUrl),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 26),
                          Text(
                            itemTitle(item.title, s.lang),
                            textAlign: TextAlign.center,
                            style: T.display(21, color: p.ink, wght: 650, height: 1.24),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            '${seriesTitle(series.title, s.lang)} · ${s('episode')} ${item.indexNo}',
                            textAlign: TextAlign.center,
                            style: T.body(13, color: p.ink3),
                          ),
                          const SizedBox(height: 8),
                          // Deliberately visible: "buffering · 0:00" and
                          // "playing · 0:04" are different bugs, and on a phone
                          // this line is the only way to tell them apart.
                          StreamBuilder<MediaSnapshot>(
                            stream: playback.stateStream,
                            builder: (context, stateSnapshot) {
                              final st = stateSnapshot.data;
                              final label = switch (st?.state) {
                                'idle' => 'idle',
                                'connecting' => 'connecting',
                                'buffering' => 'buffering',
                                'playing' => 'playing',
                                'ready' => 'paused',
                                'completed' => 'finished',
                                'error' => 'error',
                                _ => 'loading',
                              };
                              final healthy = st?.playing == true;
                              return Text(
                                '$label · ${clock(position.inSeconds.toDouble())}'
                                ' / ${clock(duration.inSeconds.toDouble())}',
                                style: T.num(
                                  11.5,
                                  color: healthy ? p.ink3 : p.over,
                                  wght: 500,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    child: Column(
                      children: [
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                          ),
                          child: Slider(
                            min: 0,
                            max: maxMs <= 0 ? 1 : maxMs,
                            value: valueMs.toDouble(),
                            onChanged: maxMs <= 0
                                ? null
                                : (v) => setState(() => _dragValue = v),
                            onChangeEnd: maxMs <= 0
                                ? null
                                : (v) async {
                                    await playback.seekTo(
                                      Duration(milliseconds: v.round()),
                                    );
                                    if (mounted) setState(() => _dragValue = null);
                                  },
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                clock(position.inMilliseconds / 1000),
                                style: T.num(12, color: p.ink3, wght: 500),
                              ),
                              Text(
                                '- ${clock((duration - position).inMilliseconds / 1000)}',
                                style: T.num(12, color: p.ink3, wght: 500),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        _Controls(playback: playback),
                        const SizedBox(height: 12),
                        _Chips(
                          playback: playback,
                          state: state,
                          item: item,
                          series: series,
                          onSpeed: () => _pickSpeed(playback),
                          onSleep: () => _pickSleep(playback),
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _pickSpeed(PlaybackService playback) async {
    final p = Pal.of(context);
    final s = context.s;
    final current = playback.speed;
    final chosen = await showModalBottomSheet<double>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(s('speed'), style: T.display(16, color: p.ink, wght: 640)),
              ),
            ),
            for (final speed in _speeds)
              ListTile(
                onTap: () => Navigator.of(context).pop(speed),
                title: Text('$speed×'),
                trailing: (current - speed).abs() < 0.01
                    ? Icon(Icons.check, color: p.accent)
                    : null,
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (chosen != null) await playback.setSpeed(chosen);
  }

  Future<void> _pickSleep(PlaybackService playback) async {
    final p = Pal.of(context);
    final s = context.s;
    final mode = playback.sleepMode;

    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  s('sleepTimer'),
                  style: T.display(16, color: p.ink, wght: 640),
                ),
              ),
            ),
            for (final (label, _) in _sleepOptions)
              ListTile(
                onTap: () => Navigator.of(context).pop(label),
                title: Text('$label ${s('minutes')}'),
              ),
            ListTile(
              onTap: () => Navigator.of(context).pop('episode'),
              title: Text(s('sleepEndOfEpisode')),
              trailing: mode == SleepMode.endOfEpisode
                  ? Icon(Icons.check, color: p.accent)
                  : null,
            ),
            ListTile(
              onTap: () => Navigator.of(context).pop('off'),
              title: Text(s('sleepOff')),
              trailing: mode == SleepMode.off ? Icon(Icons.check, color: p.accent) : null,
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (choice == null) return;
    if (choice == 'off') {
      playback.cancelSleep();
    } else if (choice == 'episode') {
      playback.sleepAtEndOfEpisode();
    } else {
      final minutes = int.tryParse(choice);
      if (minutes != null) playback.sleepAfter(Duration(minutes: minutes));
    }
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.onClose});

  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
      child: Row(
        children: [
          IconButton(
            onPressed: onClose,
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 28),
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  context.s('nowPlaying').toUpperCase(),
                  style: T.body(10, color: p.ink3, wght: 640, spacing: 1.4),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.body(12.5, color: p.ink2, wght: 500),
                ),
              ],
            ),
          ),
          const SizedBox(width: 44),
        ],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.playback});

  final PlaybackService playback;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _RoundButton(
          icon: Icons.skip_previous_rounded,
          size: 26,
          tooltip: s('previous'),
          onTap: playback.previous,
          color: p.ink2,
        ),
        _SkipButton(
          seconds: 30,
          forward: false,
          onTap: () => playback.skipBy(-30),
          tooltip: s('back30'),
        ),
        StreamBuilder<bool>(
          stream: playback.playingStream,
          builder: (context, snapshot) {
            final playing = snapshot.data ?? playback.isPlaying;
            return GestureDetector(
              onTap: playback.playPause,
              child: Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
                child: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 40,
                  color: p.accentInk,
                ),
              ),
            );
          },
        ),
        _SkipButton(
          seconds: 30,
          forward: true,
          onTap: () => playback.skipBy(30),
          tooltip: s('fwd30'),
        ),
        _RoundButton(
          icon: Icons.skip_next_rounded,
          size: 26,
          tooltip: s('next'),
          onTap: playback.next,
          color: p.ink2,
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    required this.color,
    required this.size,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 26,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: size, color: color),
        ),
      ),
    );
  }
}

class _SkipButton extends StatelessWidget {
  const _SkipButton({
    required this.seconds,
    required this.forward,
    required this.onTap,
    required this.tooltip,
  });

  final int seconds;
  final bool forward;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 26,
        child: SizedBox(
          width: 46,
          height: 46,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                forward ? Icons.rotate_right_rounded : Icons.rotate_left_rounded,
                size: 32,
                color: p.ink2,
              ),
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text('$seconds', style: T.num(10.5, color: p.ink2, wght: 700)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips({
    required this.playback,
    required this.state,
    required this.item,
    required this.series,
    required this.onSpeed,
    required this.onSleep,
  });

  final PlaybackService playback;
  final AppState state;
  final Item item;
  final Series series;
  final VoidCallback onSpeed;
  final VoidCallback onSleep;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;
    final itemId = item.id;
    final speedLabel = '${playback.speed}×';
    final sleepMode = playback.sleepMode;
    final sleepLabel = switch (sleepMode) {
      SleepMode.off => s('sleep'),
      SleepMode.endOfEpisode => s('sleepEndOfEpisode'),
      SleepMode.timed => '${playback.sleepTotal?.inMinutes ?? 0} ${s('minutes')}',
    };

    final downloaded = state.downloads.isDownloaded(itemId);
    final downloading = state.downloads.isDownloading(itemId);

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        Pill(
          label: speedLabel,
          icon: Icons.speed_rounded,
          active: (playback.speed - 1.0).abs() > 0.01,
          onTap: onSpeed,
        ),
        Pill(
          label: sleepLabel,
          icon: Icons.bedtime_outlined,
          active: sleepMode != SleepMode.off,
          onTap: onSleep,
        ),
        Pill(
          label: downloading
              ? '${((state.downloads.progressOf(itemId) ?? 0) * 100).round()}%'
              : downloaded
              ? s('downloaded')
              : s('download'),
          icon: downloading
              ? Icons.downloading_rounded
              : downloaded
              ? Icons.download_done_rounded
              : Icons.download_outlined,
          active: downloaded,
          color: downloaded ? p.good : null,
          onTap: () async {
            if (downloading) return;
            if (downloaded) {
              await state.downloads.remove(itemId);
            } else {
              await downloadItem(context, series: series, item: item);
            }
          },
        ),
      ],
    );
  }
}
