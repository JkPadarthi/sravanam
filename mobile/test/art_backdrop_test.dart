import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sravanam/art_backdrop.dart';
import 'package:sravanam/theme.dart';

/// One solid-colour frame, delivered synchronously so the test never races
/// image decoding. Stands in for a cover whose dominant colour we know.
class _SolidCover extends ImageProvider<_SolidCover> {
  _SolidCover(this.color);

  final Color color;
  static const int _side = 64;

  @override
  Future<_SolidCover> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_SolidCover>(this);

  @override
  ImageStreamCompleter loadImage(
    _SolidCover key,
    ImageDecoderCallback decode,
  ) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
      const Rect.fromLTWH(0, 0, 64, 64),
      Paint()..color = color,
    );
    final image = recorder.endRecording().toImageSync(_side, _side);
    return OneFrameImageStreamCompleter(
      SynchronousFuture<ImageInfo>(ImageInfo(image: image)),
    );
  }

  @override
  bool operator ==(Object other) => other is _SolidCover && other.color == color;

  @override
  int get hashCode => color.hashCode;
}

Future<ui.Image> _render(WidgetTester tester, ImageProvider? provider) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      home: RepaintBoundary(
        key: key,
        child: ArtBackdrop(
          image: provider,
          child: const SizedBox(width: 320, height: 640),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(boundary.toImage))!;
}

/// Mean colour of a small patch, at fractional page coordinates, as 0–255
/// ints — `Color.r/.g/.b` are 0–1 doubles since Flutter 3.27, so comparing
/// them against hex values silently compares against nothing.
typedef _Rgb = ({int r, int g, int b});

Future<_Rgb> _patchAt(WidgetTester tester, ui.Image image, double fy) async {
  final raw = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  final bytes = raw!;
  final x0 = (image.width * 0.45).round();
  final x1 = (image.width * 0.55).round();
  final y = (image.height * fy).round().clamp(0, image.height - 1);

  var r = 0, g = 0, b = 0, n = 0;
  for (var x = x0; x < x1; x++) {
    final i = (y * image.width + x) * 4;
    r += bytes.getUint8(i);
    g += bytes.getUint8(i + 1);
    b += bytes.getUint8(i + 2);
    n++;
  }
  return (r: r ~/ n, g: g ~/ n, b: b ~/ n);
}

void main() {
  const gold = Color(0xFFC8892A);
  const blue = Color(0xFF1B3A8F);

  testWidgets('the backdrop takes its colour from the artwork, not a constant',
      (tester) async {
    final goldShot = await _render(tester, _SolidCover(gold));
    final topFromGold = await _patchAt(tester, goldShot, 0.04);

    final blueShot = await _render(tester, _SolidCover(blue));
    final topFromBlue = await _patchAt(tester, blueShot, 0.04);

    // Top of the page is undimmed art: a gold cover must read warm and the
    // same layout with a blue cover must read cool. If these matched, the
    // colour would be fixed rather than derived.
    expect(
      topFromGold.r,
      greaterThan(topFromGold.b),
      reason: 'gold artwork should read warm: $topFromGold',
    );
    expect(
      topFromBlue.b,
      greaterThan(topFromBlue.r),
      reason: 'blue artwork should read cool: $topFromBlue',
    );
    expect(
      (topFromGold.r - topFromBlue.r).abs(),
      greaterThan(40),
      reason: 'two different covers must produce visibly different pages',
    );
  });

  testWidgets('the scrim floors the page back to the theme background',
      (tester) async {
    final shot = await _render(tester, _SolidCover(gold));
    final top = await _patchAt(tester, shot, 0.04);
    final bottom = await _patchAt(tester, shot, 0.97);

    // Deep down the page the glow is scrimmed away, so the controls sit on
    // the theme background (#0E1715) however warm the artwork is.
    expect(
      bottom.g,
      greaterThan(bottom.r),
      reason: 'bottom must fall back to the green theme bg: $bottom',
    );
    expect(
      (bottom.g - bottom.r).abs(),
      lessThan(30),
      reason: 'the floor should be near-flat, not a second colour: $bottom',
    );
    expect(
      top.r,
      greaterThan(bottom.r + 40),
      reason: 'the warm top must still be far brighter than the floor',
    );
  });

  testWidgets('no artwork degrades to the theme gradient, not to a colour',
      (tester) async {
    final shot = await _render(tester, null);
    final top = await _patchAt(tester, shot, 0.02);
    // surface2 (#1E2B27) at the head of the fallback gradient.
    expect((top.r - 0x1E).abs(), lessThanOrEqualTo(6), reason: '$top');
    expect((top.g - 0x2B).abs(), lessThanOrEqualTo(6), reason: '$top');
    expect((top.b - 0x27).abs(), lessThanOrEqualTo(6), reason: '$top');
  });
}
