import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Resolves a cover [Uri] (remote `https://…` from `/catalog/series`, or the
/// cached `file://` copy when the chapter is downloaded) into an [ImageProvider].
ImageProvider? artImageFor(Uri? uri) {
  if (uri == null) return null;
  if (uri.scheme == 'file') {
    final path = uri.toFilePath();
    if (!File(path).existsSync()) return null;
    return FileImage(File(path));
  }
  return NetworkImage(uri.toString());
}

/// The page backdrop taken from the playing artwork itself.
///
/// The colour is never a constant: it is whatever that series' cover art is,
/// blurred and saturated. Bala Kanda's golden art reads amber, a blue cover
/// reads blue, and a series with no artwork degrades to the plain theme
/// gradient rather than to a colour someone picked by hand.
///
/// Depth (this is the "warmest at the artwork, clean under the controls"
/// shape): full-strength art at the top, a light wash by mid-page, a hard
/// scrim through 72–94 % so the transport controls sit on near-solid
/// [Pal.bg]. Those four stops are the only thing to touch if the mood should
/// run deeper or shallower.
class ArtBackdrop extends StatelessWidget {
  const ArtBackdrop({super.key, required this.image, required this.child});

  /// Cover art for the playing series. `null` = no artwork, which is a valid
  /// state (the catalogue can be browsed before sign-in, and some series have
  /// no cover image at all).
  final ImageProvider? image;

  final Widget child;

  /// Blur radius in logical pixels. Matches the web client's 42 px scaled for
  /// a phone-width page.
  static const double _sigma = 26;

  /// The art is downsampled before blurring — at 26 px of blur the extra
  /// resolution is invisible, and a full-screen texture blur is the one thing
  /// in this screen that could cost frames on a weak device.
  static const int _sampleWidth = 128;

  static const double _saturation = 1.3;

  /// Luminance-preserving saturation matrix, the same 1.3 the web applies.
  static final ColorFilter _saturate = ColorFilter.matrix(_saturationMatrix(
    _saturation,
  ));

  static List<double> _saturationMatrix(double s) => <double>[
    0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s, 0, 0, //
    0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s, 0, 0, //
    0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s, 0, 0, //
    0, 0, 0, 1, 0, //
  ];

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final provider = image;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.surface2, p.bg, p.bg],
          stops: const [0, 0.45, 1],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (provider != null) _art(provider),
          _scrim(p.bg),
          child,
        ],
      ),
    );
  }

  Widget _art(ImageProvider provider) {
    return ClipRect(
      child: Transform.scale(
        scale: 1.12,
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: _sigma,
            sigmaY: _sigma,
            tileMode: TileMode.decal,
          ),
          child: ColorFiltered(
            colorFilter: _saturate,
            child: Image(
              image: ResizeImage(provider, width: _sampleWidth),
              fit: BoxFit.cover,
              filterQuality: FilterQuality.low,
              gaplessPlayback: true,
              // A missing or slow cover must cost the mood, never the screen.
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }

  /// Full-strength at the top, washing in by mid-page, then hard back to the
  /// theme background so the slider, timestamps and buttons stay legible —
  /// gold on amber is where that fight is lost.
  Widget _scrim(Color bg) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            bg.withValues(alpha: 0),
            bg.withValues(alpha: 0.18),
            bg.withValues(alpha: 0.80),
            bg,
          ],
          stops: const [0, 0.46, 0.72, 0.94],
        ),
      ),
    );
  }
}
