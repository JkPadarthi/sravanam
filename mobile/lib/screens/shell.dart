import 'package:material_ui/material_ui.dart';

import '../screens/downloads_screen.dart';
import '../screens/home_screen.dart';
import '../screens/library_screen.dart';
import '../screens/player_screen.dart';
import '../screens/requests_screen.dart';
import '../screens/verify_email_screen.dart';
import '../scope.dart';
import '../strings.dart';
import '../telugu_titles.dart';
import '../theme.dart';
import '../widgets.dart';

/// Four tabs, one mini player that survives every tab change.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  static const List<Widget> _tabs = [
    HomeScreen(),
    LibraryScreen(),
    DownloadsScreen(),
    RequestsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;
    final state = AppScope.of(context);
    final downloadCount = state.downloads.count;

    // Unconfirmed email: the one verification screen opens by itself once per
    // launch; after "Later" a slim banner stays. Listening is never blocked.
    if (state.needsVerification && !state.verifyPromptShown) {
      state.verifyPromptShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).push(
          MaterialPageRoute<bool>(builder: (_) => const VerifyEmailScreen()),
        );
      });
    }

    final items = [
      (_NavItem(Icons.home_outlined, Icons.home_rounded, s('home')), 0),
      (_NavItem(Icons.menu_book_outlined, Icons.menu_book_rounded, s('library')), 1),
      (_NavItem(Icons.download_outlined, Icons.download_rounded, s('downloads')), 2),
      (_NavItem(Icons.forum_outlined, Icons.forum_rounded, s('requests')), 3),
    ];

    return Scaffold(
      body: Column(
        children: [
          if (state.needsVerification) const _VerifyBanner(),
          Expanded(
            // The banner already sits below the status bar; the tabs must not
            // add that inset a second time.
            child: MediaQuery.removePadding(
              context: context,
              removeTop: state.needsVerification,
              child: IndexedStack(index: _tab, children: _tabs),
            ),
          ),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: p.surface,
          border: Border(top: BorderSide(color: p.line)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MiniPlayer(),
              SizedBox(
                height: 58,
                child: Row(
                  children: [
                    for (final (item, index) in items)
                      Expanded(
                        child: _NavButton(
                          item: item,
                          selected: _tab == index,
                          badge: index == 2 && downloadCount > 0 ? downloadCount : null,
                          onTap: () => setState(() => _tab = index),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.icon, this.activeIcon, this.label);

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final color = selected ? p.accentText : p.ink3;
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(selected ? item.activeIcon : item.icon, size: 23, color: color),
              if (badge != null)
                Positioned(
                  right: -9,
                  top: -3,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: p.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$badge',
                      style: T.num(10, color: p.accentInk, wght: 700),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          Text(item.label, style: T.body(10.5, color: color, wght: 550, spacing: 0.1)),
        ],
      ),
    );
  }
}

/// Compact bar that appears whenever a queue exists, above the tab bar.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final playback = state.playback;
    final p = Pal.of(context);

    if (!playback.hasQueue) return const SizedBox.shrink();
    final item = playback.current;
    final series = playback.series;
    if (item == null || series == null) return const SizedBox.shrink();

    return StreamBuilder<Duration>(
      stream: playback.positionStream,
      builder: (context, snapshot) {
        final position = snapshot.data ?? Duration.zero;
        final duration = playback.duration ?? Duration(seconds: 1);
        final fraction = duration.inMilliseconds == 0
            ? 0.0
            : position.inMilliseconds / duration.inMilliseconds;

        return Material(
          color: p.surface,
          child: InkWell(
            onTap: () => openPlayer(context),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                  child: Row(
                    children: [
                      Cover(
                        series: series,
                        baseUrl: state.baseUrl,
                        size: 40,
                        radius: 9,
                        uriOverride: item.bookCoverUri(state.baseUrl),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              itemTitle(item.title, state.lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: T.body(13.5, color: p.ink, wght: 540),
                            ),
                            Text(
                              playback.currentIsOffline
                                  ? '${seriesTitle(series.title, state.lang)} · ${context.s('offline')}'
                                  : seriesTitle(series.title, state.lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: T.body(11.5, color: p.ink3),
                            ),
                          ],
                        ),
                      ),
                      _MiniButton(
                        icon: Icons.replay_30_rounded,
                        onTap: () => playback.skipBy(-30),
                      ),
                      _MiniButton(
                        icon: playback.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        big: true,
                        onTap: playback.playPause,
                      ),
                      _MiniButton(
                        icon: Icons.skip_next_rounded,
                        onTap: playback.next,
                      ),
                    ],
                  ),
                ),
                ProgressLine(value: fraction, height: 2),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({required this.icon, required this.onTap, this.big = false});

  final IconData icon;
  final VoidCallback onTap;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return InkResponse(
      onTap: onTap,
      radius: 22,
      child: Padding(
        padding: EdgeInsets.all(big ? 6 : 8),
        child: Icon(icon, size: big ? 30 : 21, color: big ? p.ink : p.ink2),
      ),
    );
  }
}

/// "Please confirm your email address." — one tap to the verification screen.
class _VerifyBanner extends StatelessWidget {
  const _VerifyBanner();

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Material(
      color: p.accentSoft,
      child: SafeArea(
        bottom: false,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<bool>(builder: (_) => const VerifyEmailScreen()),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.mark_email_unread_outlined, size: 22, color: p.accentText),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      context.s('verifyBanner'),
                      style: T.body(15, color: p.ink, wght: 560),
                    ),
                  ),
                  Icon(Icons.chevron_right, color: p.ink3),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
