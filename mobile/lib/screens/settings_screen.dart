import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../scope.dart';
import '../strings.dart';
import '../theme.dart';
import 'account_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String? _probe;
  bool _probing = false;

  /// Asks the server for the first 4 KB of whatever is playing (or episode 1).
  /// This is how a phone without a console reports "can I reach the audio at
  /// all" — a 206/200 here with the last playback error above it separates a
  /// network problem from a player problem.
  Future<void> _runProbe() async {
    final state = AppScope.read(context);
    setState(() {
      _probing = true;
      _probe = null;
    });
    final result = await state.api.probeMedia(state.playback.current?.id ?? 1);
    if (!mounted) return;
    setState(() {
      _probing = false;
      _probe = result;
    });
  }

  /// A ranged read of 512 KB — closer to "does this stream actually flow" than
  /// the 4 KB check, which any proxy will satisfy from its first packet.
  Future<void> _runBigProbe() async {
    final state = AppScope.read(context);
    setState(() {
      _probing = true;
      _probe = null;
    });
    final result = await state.api.probeMedia(
      state.playback.current?.id ?? 1,
      bytes: 512 * 1024,
    );
    if (!mounted) return;
    setState(() {
      _probing = false;
      _probe = result;
    });
  }

  /// Has Media3 itself open the current episode (or episode 1), from disk if it
  /// is downloaded. The byte probes above only prove the server answers; this
  /// proves ExoPlayer can parse what it gets, and a failure carries the HTTP
  /// status. It plays nothing, so it neither fights playback for audio focus
  /// nor disturbs the queue — a second engine's tone proved neither.
  Future<void> _runPlayerCheck() async {
    final state = AppScope.read(context);
    setState(() {
      _probing = true;
      _probe = null;
    });
    final result = await state.playback.probe(state.playback.current?.id ?? 1);
    if (!mounted) return;
    setState(() {
      _probing = false;
      _probe = 'player: $result';
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;

    return Scaffold(
      appBar: AppBar(
        title: Text(s('settings'), style: T.display(17, color: p.ink, wght: 640)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 32),
        children: [
          // ---------------------------------------------------------- account
          // The whole card opens Account: phones signed in, password, delete.
          Material(
            color: p.surface,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AccountScreen()),
              ),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.line),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: Text(
                        state.user?.initial ?? '?',
                        style: T.display(20, color: p.accentInk, wght: 650),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            state.user?.name ?? '',
                            style: T.display(16, color: p.ink, wght: 620),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            state.user?.email ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: T.body(12.5, color: p.ink3),
                          ),
                        ],
                      ),
                    ),
                    if (state.user?.isAdmin == true)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: p.accentSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'admin',
                          style: T.body(10.5, color: p.accentText, wght: 620),
                        ),
                      ),
                    const SizedBox(width: 6),
                    Semantics(
                      label: s('accountTitle'),
                      child: Icon(Icons.chevron_right, color: p.ink3),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (state.needsVerification) ...[
            const SizedBox(height: 10),
            Text(s('verifyBanner'), style: T.body(14, color: p.accentText, wght: 560)),
          ],

          const SizedBox(height: 24),
          _Label(s('appearance')),
          SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              backgroundColor: p.surface,
              foregroundColor: p.ink2,
              selectedBackgroundColor: p.accentSoft,
              selectedForegroundColor: p.accentText,
              side: BorderSide(color: p.line),
              textStyle: T.body(13, wght: 540),
            ),
            segments: [
              ButtonSegment(value: ThemeMode.dark, label: Text(s('dark'))),
              ButtonSegment(value: ThemeMode.light, label: Text(s('light'))),
              ButtonSegment(value: ThemeMode.system, label: Text(s('system'))),
            ],
            selected: {state.themeMode},
            onSelectionChanged: (values) => state.setThemeMode(values.first),
          ),

          const SizedBox(height: 22),
          _Label(s('language')),
          SegmentedButton<Lang>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              backgroundColor: p.surface,
              foregroundColor: p.ink2,
              selectedBackgroundColor: p.accentSoft,
              selectedForegroundColor: p.accentText,
              side: BorderSide(color: p.line),
              textStyle: T.body(13, wght: 540),
            ),
            segments: [
              ButtonSegment(value: Lang.en, label: Text(s('english'))),
              ButtonSegment(value: Lang.te, label: Text(s('telugu'))),
            ],
            selected: {state.lang},
            onSelectionChanged: (values) => state.setLang(values.first),
          ),

          const SizedBox(height: 24),
          _Label(s('storage')),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.line),
            ),
            child: Row(
              children: [
                Icon(Icons.sd_storage_outlined, size: 19, color: p.ink3),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${state.downloads.count} · ${_size(state.downloads.bytes)}',
                    style: T.body(13.5, color: p.ink),
                  ),
                ),
                TextButton(
                  onPressed: state.downloads.count == 0
                      ? null
                      : () async {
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
                        },
                  child: Text(s('clearDownloads')),
                ),
              ],
            ),
          ),

          const SizedBox(height: 26),
          OutlinedButton.icon(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(s('signOut')),
                  content: Text(s('signOutBody')),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: Text(s('cancel')),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      child: Text(s('signOut')),
                    ),
                  ],
                ),
              );
              if (ok != true) return;
              await state.signOut();
              if (!context.mounted) return;
              Navigator.of(context).maybePop();
            },
            icon: const Icon(Icons.logout, size: 18),
            label: Text(s('signOut')),
          ),

          const SizedBox(height: 10),
          Row(
            children: [
              TextButton(
                onPressed: () => _open(
                  '${Config.apiBase}/privacy',
                ),
                child: Text(s('privacy')),
              ),
              TextButton(
                onPressed: () => _open(
                  '${Config.apiBase}/delete-account',
                ),
                child: Text(s('dataDeletion')),
              ),
            ],
          ),

          const SizedBox(height: 8),
          // Delete account lives in Account (one tap up), next to the other
          // account actions.
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AccountScreen()),
            ),
            child: Text(s('deleteAccount')),
          ),

          const SizedBox(height: 26),
          _Label('Playback diagnostics'),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Config.apiBase.replaceFirst(RegExp(r'^https?://'), ''),
                  style: T.body(12.5, color: p.ink2),
                ),
                const SizedBox(height: 4),
                Text(
                  'Last error: ${state.playback.lastError ?? 'none'}',
                  style: T.body(12, color: p.ink3, height: 1.4),
                ),
                Text(
                  'Last load: ${state.playback.lastLoadFailure ?? 'ok'}',
                  style: T.body(12, color: p.ink3, height: 1.4),
                ),
                // Raw reasons live here, never in an error people see.
                Text(
                  'Last API error: ${state.api.lastError ?? 'none'} · '
                  'session ${state.api.isLegacy ? 'legacy' : 'app2'} · '
                  'refreshes ${state.api.refreshCount}',
                  style: T.body(12, color: p.ink3, height: 1.4),
                ),
                Text(
                  'Engine: ${state.playback.engineReady ? 'ready' : 'not created'} · '
                  'playing ${state.playback.isPlaying} · '
                  '${state.playback.diagnostics}',
                  style: T.body(12, color: p.ink3, height: 1.4),
                ),
                if (_probe != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Media check: $_probe',
                    style: T.body(12, color: p.ink2, height: 1.4),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: _probing ? null : _runProbe,
                      child: Text(_probing ? 'Checking…' : 'Media check'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _probing ? null : _runPlayerCheck,
                      child: const Text('Player check'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _probing ? null : _runBigProbe,
                      child: const Text('512 KB'),
                    ),
                    const SizedBox(width: 10),
                    if (state.playback.lastError != null)
                      TextButton(
                        onPressed: state.playback.clearError,
                        child: const Text('Clear'),
                      ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 26),
          _Label(s('about')),
          Text(
            '${s('version')} ${Config.version}',
            style: T.body(13, color: p.ink2),
          ),
          const SizedBox(height: 6),
          Text(
            s('freeNote'),
            style: T.body(12, color: p.ink3, height: 1.5),
          ),
          const SizedBox(height: 6),
          Text(
            s('deleteAccountNote'),
            style: T.body(12, color: p.ink3, height: 1.5),
          ),
          const SizedBox(height: 18),
          Center(
            child: Text(
              '${Config.brandMark}  ${Config.appName}',
              style: T.display(13, color: p.ink3, wght: 600),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(url)));
    }
  }

  static String _size(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: T.body(
          11.5,
          color: Pal.of(context).ink3,
          wght: 620,
          spacing: 1.3,
        ),
      ),
    );
  }
}
