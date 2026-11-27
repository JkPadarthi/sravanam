import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'app_state.dart';
import 'config.dart';
import 'screens/login_screen.dart';
import 'screens/shell.dart';
import 'scope.dart';
import 'strings.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Must run before any AudioPlayer is created: this is what puts playback in
  // the media notification and behind the lock-screen controls.
  await JustAudioBackground.init(
    androidNotificationChannelId: Config.audioChannelId,
    androidNotificationChannelName: Config.audioChannelName,
    androidNotificationOngoing: true,
    androidStopForegroundOnPause: true,
  );

  final state = AppState();
  runApp(SravanamApp(state: state));
  unawaited(state.boot());
}

class SravanamApp extends StatelessWidget {
  const SravanamApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) => MaterialApp(
        title: Config.appName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: state.themeMode,
        builder: (context, child) => AppScope(
          state: state,
          child: StringsProvider(
            lang: state.lang,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
        home: switch (state.phase) {
          Phase.booting => const Splash(),
          Phase.signedOut => const LoginScreen(),
          Phase.signedIn => const Shell(),
        },
      ),
    );
  }
}

class Splash extends StatelessWidget {
  const Splash({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(Config.brandMark, style: T.display(46, color: p.accent, wght: 600)),
            const SizedBox(height: 10),
            Text(Config.appName, style: T.display(24, color: p.ink, wght: 650)),
            const SizedBox(height: 26),
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2, color: p.ink3),
            ),
          ],
        ),
      ),
    );
  }
}
