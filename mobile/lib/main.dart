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

  final state = AppState();

  // Paint first, always. The first build awaited JustAudioBackground.init()
  // before runApp(); on Android the media service was never declared in the
  // manifest, so that call never returned and the app sat on a blank window
  // forever. Anything that talks to a platform service is now strictly an
  // enhancement: if it fails or hangs, the UI is already on screen.
  runApp(SravanamApp(state: state));

  unawaited(_startPlaybackService());
  unawaited(state.boot());
}

/// Brings up the background media service (notification + lock-screen controls).
/// Failure costs the notification, not the app.
Future<void> _startPlaybackService() async {
  try {
    await JustAudioBackground.init(
      androidNotificationChannelId: Config.audioChannelId,
      androidNotificationChannelName: Config.audioChannelName,
      androidNotificationOngoing: true,
      // Keeping the service in the foreground through a pause is what the
      // plugin README recommends on Android 12+, where restarting a foreground
      // service from the background throws ForegroundServiceStartNotAllowed.
      androidStopForegroundOnPause: false,
    ).timeout(const Duration(seconds: 12));
  } on TimeoutException {
    debugPrint(
      'audio_service: init timed out — playback continues in-app without a '
      'media notification. Check that AudioService + MediaButtonReceiver are '
      'declared in AndroidManifest.xml and that MainActivity extends '
      'AudioServiceActivity.',
    );
  } on Exception catch (e) {
    debugPrint('audio_service: init failed ($e) — playback continues in-app.');
  }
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
