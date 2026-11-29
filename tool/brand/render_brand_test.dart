// Renders the brand PNGs (launcher icon layers and splash images) from BrandMarkPainter, the same
// paths and gradients as assets/brand/icon.svg and logo.svg (owner logo 2026-11-29, S-510..S-513).
// Not part of the normal test run. Regenerate with:
//   flutter test tool/brand/render_brand_test.dart
// then: dart run flutter_launcher_icons && dart run flutter_native_splash:create
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitify/ui/painters/brand_mark_painter.dart';
import 'package:splitify/ui/theme/app_colors.dart';

Future<void> _render(String path, int size, BrandMarkPainter painter, {double inset = 0}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final s = size.toDouble();
  canvas.translate(s * inset, s * inset);
  painter.paint(canvas, Size.square(s * (1 - inset * 2)));
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
}

/// Adaptive icon layers: 108 dp canvas, 72 dp shown, 66 dp safe circle. At 0.72 the mark is about
/// 54 dp across, inside the safe circle and the same share of the shown area as in the app icon.
const _adaptiveScale = 0.72;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('render brand PNGs', () async {
    const dir = 'assets/brand';
    // Legacy launcher icon: full-bleed white square, the launcher masks it.
    await _render('$dir/icon.png', 1024, const BrandMarkPainter(background: true, fullBleed: true));
    await _render(
      '$dir/icon_background.png',
      1024,
      const BrandMarkPainter(background: true, fullBleed: true, markScale: 0),
    );
    await _render(
      '$dir/icon_foreground.png',
      1024,
      const BrandMarkPainter(markScale: _adaptiveScale),
    );
    // Android 13 themed icon: the silhouette only (the launcher tints it).
    await _render(
      '$dir/icon_monochrome.png',
      1024,
      const BrandMarkPainter(color: AppPalette.brandTile, markScale: _adaptiveScale),
    );
    // Splash: the white app icon tile, centred (legacy) and inside the Android 12 icon circle (at
    // inset 0.23 its rounded corners stay inside the 2/3 mask circle).
    await _render('$dir/splash.png', 768, const BrandMarkPainter(background: true));
    await _render(
      '$dir/splash_android12.png',
      1152,
      const BrandMarkPainter(background: true),
      inset: 0.23,
    );
  });
}
