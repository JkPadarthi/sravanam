/// App-wide constants.
///
/// Sravanam is served from exactly one place. The app has no server picker and
/// no fallback address: every request — catalogue, audio, downloads, progress —
/// goes to [apiBase]. If the host ever moves, that is a new build, on purpose.
class Config {
  const Config._();

  /// The one and only source of data. Live since 2026-11-28, behind Cloudflare,
  /// backed by the homelab Pi.
  static const String apiBase = 'https://sravanam.98487840.xyz';

  static const String appName = 'Sravanam';
  static const String brandMark = 'శ్ర';

  /// Shown in Settings → About. Kept in step with `pubspec.yaml` by hand; the
  /// build script refuses to ship an APK whose versionName disagrees.
  static const String version = '1.0.1';

  /// Android notification channel for background playback.
  static const String audioChannelId = 'com.jkpadarthi.sravanam.channel.audio';
  static const String audioChannelName = 'Sravanam playback';

  /// A position this close to the end counts as finished, so the resume row
  /// stops offering an episode the listener has already heard.
  static const double finishedRatio = 0.97;
}
