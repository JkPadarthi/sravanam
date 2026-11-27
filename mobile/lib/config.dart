/// Build-time and app-wide constants.
///
/// The API has no public hostname yet: `sravanam.12129090.xyz` currently answers
/// with the proxy's default page, so the working address is the tailnet one.
/// Override at build time with
///   flutter build apk --dart-define=API_BASE=https://sravanam.example.com
/// or per-device in Settings → Server.
class Config {
  const Config._();

  /// Compile-time default. Kept as a tailnet address on purpose: the app must
  /// work the moment it is installed on a phone that is on the tailnet.
  static const String fallbackBaseUrl = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'http://100.111.215.112:8110',
  );

  static const String appName = 'Sravanam';
  static const String brandMark = 'శ్ర';

  /// Shown in Settings → About. Kept in step with `pubspec.yaml` by hand; the
  /// build script refuses to ship an APK whose versionName disagrees.
  static const String version = '1.0.0';

  /// Android notification channel for background playback.
  static const String audioChannelId = 'com.jkpadarthi.sravanam.channel.audio';
  static const String audioChannelName = 'Sravanam playback';

  /// A position this close to the end counts as finished, so the resume row
  /// stops offering an episode the listener has already heard.
  static const double finishedRatio = 0.97;

  /// Trim slashes so `https://host/` and `https://host` build the same URLs.
  static String normaliseBase(String raw) {
    var v = raw.trim();
    if (v.isEmpty) return fallbackBaseUrl;
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    if (!v.startsWith('http://') && !v.startsWith('https://')) {
      v = 'https://$v';
    }
    return v;
  }
}
