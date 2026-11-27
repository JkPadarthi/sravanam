import 'package:material_ui/material_ui.dart';

/// Sravanam's design system — "Night pantry", ported from `web/style.css`.
///
/// Deep spruce surfaces, saffron for action, Bricolage Grotesque for headings
/// and numerals, Instrument Sans for UI. Dark is the default; the warm light
/// palette is the same tokens on paper.
@immutable
class Pal extends ThemeExtension<Pal> {
  const Pal({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.surface3,
    required this.line,
    required this.lineStrong,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.accent,
    required this.accentHover,
    required this.accentInk,
    required this.accentSoft,
    required this.accentText,
    required this.good,
    required this.goodSoft,
    required this.info,
    required this.infoSoft,
    required this.over,
  });

  final Color bg,
      surface,
      surface2,
      surface3,
      line,
      lineStrong,
      ink,
      ink2,
      ink3,
      accent,
      accentHover,
      accentInk,
      accentSoft,
      accentText,
      good,
      goodSoft,
      info,
      infoSoft,
      over;

  static const Pal dark = Pal(
    bg: Color(0xFF0E1715),
    surface: Color(0xFF16211E),
    surface2: Color(0xFF1E2B27),
    surface3: Color(0xFF283833),
    line: Color(0x14DCF0E6),
    lineStrong: Color(0x29DCF0E6),
    ink: Color(0xFFECF1EA),
    ink2: Color(0xFFA9B8B1),
    ink3: Color(0xFF74847D),
    accent: Color(0xFFF4B33D),
    accentHover: Color(0xFFF7BF55),
    accentInk: Color(0xFF1C1405),
    accentSoft: Color(0x24F4B33D),
    accentText: Color(0xFFF4B33D),
    good: Color(0xFF5FCB8A),
    goodSoft: Color(0x245FCB8A),
    info: Color(0xFF5AB8E8),
    infoSoft: Color(0x245AB8E8),
    over: Color(0xFFFF7A5C),
  );

  static const Pal light = Pal(
    bg: Color(0xFFF4EFE4),
    surface: Color(0xFFFFFDF8),
    surface2: Color(0xFFEFE8D9),
    surface3: Color(0xFFE4DBC7),
    line: Color(0x1A281E0A),
    lineStrong: Color(0x33281E0A),
    ink: Color(0xFF1B1A16),
    ink2: Color(0xFF4E4A40),
    ink3: Color(0xFF7A7466),
    accent: Color(0xFFE8A228),
    accentHover: Color(0xFFF0B040),
    accentInk: Color(0xFF1C1405),
    accentSoft: Color(0x24D08A12),
    accentText: Color(0xFF9A5B00),
    good: Color(0xFF2E8A55),
    goodSoft: Color(0x1F2E8A55),
    info: Color(0xFF2577A8),
    infoSoft: Color(0x1F2577A8),
    over: Color(0xFFC9472D),
  );

  static Pal of(BuildContext context) =>
      Theme.of(context).extension<Pal>() ?? Pal.dark;

  @override
  Pal copyWith() => this;

  @override
  Pal lerp(ThemeExtension<Pal>? other, double t) {
    if (other is! Pal) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return Pal(
      bg: c(bg, other.bg),
      surface: c(surface, other.surface),
      surface2: c(surface2, other.surface2),
      surface3: c(surface3, other.surface3),
      line: c(line, other.line),
      lineStrong: c(lineStrong, other.lineStrong),
      ink: c(ink, other.ink),
      ink2: c(ink2, other.ink2),
      ink3: c(ink3, other.ink3),
      accent: c(accent, other.accent),
      accentHover: c(accentHover, other.accentHover),
      accentInk: c(accentInk, other.accentInk),
      accentSoft: c(accentSoft, other.accentSoft),
      accentText: c(accentText, other.accentText),
      good: c(good, other.good),
      goodSoft: c(goodSoft, other.goodSoft),
      info: c(info, other.info),
      infoSoft: c(infoSoft, other.infoSoft),
      over: c(over, other.over),
    );
  }
}

/// Text styles. Weights come from the variable fonts' `wght` axis, so a single
/// TTF per family gives every weight without bundling six files.
class T {
  const T._();

  static TextStyle display(
    double size, {
    Color? color,
    double wght = 700,
    double height = 1.12,
    double spacing = -0.6,
  }) => TextStyle(
    fontFamily: 'Bricolage',
    fontSize: size,
    height: height,
    letterSpacing: spacing,
    color: color,
    fontWeight: _weight(wght),
    fontVariations: [FontVariation('wght', wght)],
  );

  static TextStyle body(
    double size, {
    Color? color,
    double wght = 400,
    double height = 1.45,
    double spacing = 0,
  }) => TextStyle(
    fontFamily: 'InstrumentSans',
    fontSize: size,
    height: height,
    letterSpacing: spacing,
    color: color,
    fontWeight: _weight(wght),
    fontVariations: [FontVariation('wght', wght)],
  );

  /// Numerals in the player's clock and durations read better in the display
  /// face: tabular-ish, tighter, more legible at small sizes.
  static TextStyle num(double size, {Color? color, double wght = 600}) =>
      display(size, color: color, wght: wght, spacing: 0, height: 1.2);

  static FontWeight _weight(double wght) {
    if (wght <= 350) return FontWeight.w300;
    if (wght <= 450) return FontWeight.w400;
    if (wght <= 550) return FontWeight.w500;
    if (wght <= 650) return FontWeight.w600;
    if (wght <= 750) return FontWeight.w700;
    return FontWeight.w800;
  }
}

class AppTheme {
  const AppTheme._();

  static ThemeData dark() => _build(Brightness.dark, Pal.dark);

  static ThemeData light() => _build(Brightness.light, Pal.light);

  static ThemeData _build(Brightness brightness, Pal p) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.accent,
      onPrimary: p.accentInk,
      primaryContainer: p.accentSoft,
      onPrimaryContainer: p.accentText,
      secondary: p.info,
      onSecondary: p.accentInk,
      secondaryContainer: p.infoSoft,
      onSecondaryContainer: p.info,
      tertiary: p.good,
      onTertiary: p.accentInk,
      error: p.over,
      onError: p.accentInk,
      surface: p.surface,
      onSurface: p.ink,
      surfaceContainerHighest: p.surface2,
      onSurfaceVariant: p.ink2,
      outline: p.lineStrong,
      outlineVariant: p.line,
      shadow: const Color(0x66000000),
      scrim: const Color(0x99000000),
      inverseSurface: p.ink,
      onInverseSurface: p.bg,
      inversePrimary: p.accentText,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bg,
      canvasColor: p.bg,
      splashFactory: InkSparkle.splashFactory,
      dividerColor: p.line,
      extensions: [p],
      fontFamily: 'InstrumentSans',
      textTheme: _textTheme(p),
      appBarTheme: AppBarTheme(
        backgroundColor: p.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.ink,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: T.display(19, color: p.ink, wght: 650),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.surface3,
        contentTextStyle: T.body(14, color: p.ink),
        actionTextColor: p.accent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface2,
        hintStyle: T.body(15, color: p.ink3),
        labelStyle: T.body(14, color: p.ink2),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.over),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.over, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: p.accentInk,
          minimumSize: const Size(0, 52),
          textStyle: T.body(15.5, wght: 620),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accentText,
          textStyle: T.body(14.5, wght: 550),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          side: BorderSide(color: p.lineStrong),
          minimumSize: const Size(0, 46),
          textStyle: T.body(14.5, wght: 550),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.accent,
        inactiveTrackColor: p.lineStrong,
        thumbColor: p.accent,
        overlayColor: p.accentSoft,
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent,
        linearTrackColor: p.lineStrong,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: T.display(18, color: p.ink, wght: 650),
        contentTextStyle: T.body(15, color: p.ink2),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: p.ink2,
        textColor: p.ink,
        titleTextStyle: T.body(15, color: p.ink, wght: 520),
        subtitleTextStyle: T.body(13, color: p.ink3),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? p.accentInk : p.ink3,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? p.accent : p.surface3,
        ),
        trackOutlineColor: WidgetStateProperty.all(p.line),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface2,
        surfaceTintColor: Colors.transparent,
        textStyle: T.body(14.5, color: p.ink),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: p.surface3,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: T.body(12.5, color: p.ink),
      ),
    );
  }

  static TextTheme _textTheme(Pal p) => TextTheme(
    displayLarge: T.display(34, color: p.ink),
    displayMedium: T.display(28, color: p.ink),
    displaySmall: T.display(24, color: p.ink),
    headlineLarge: T.display(22, color: p.ink),
    headlineMedium: T.display(20, color: p.ink, wght: 650),
    headlineSmall: T.display(18, color: p.ink, wght: 650),
    titleLarge: T.display(17, color: p.ink, wght: 620),
    titleMedium: T.body(15.5, color: p.ink, wght: 560),
    titleSmall: T.body(14, color: p.ink2, wght: 520),
    bodyLarge: T.body(15.5, color: p.ink),
    bodyMedium: T.body(14.5, color: p.ink2),
    bodySmall: T.body(13, color: p.ink3),
    labelLarge: T.body(14, color: p.ink, wght: 560),
    labelMedium: T.body(12.5, color: p.ink2, wght: 520),
    labelSmall: T.body(11.5, color: p.ink3, wght: 500, spacing: 0.4),
  );
}
