import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'config.dart';
import 'notices.dart';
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
        scaffoldMessengerKey: messengerKey,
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
            Image.asset('assets/icon.png', width: 88, height: 88, filterQuality: FilterQuality.medium),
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
