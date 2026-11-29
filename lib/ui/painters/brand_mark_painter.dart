import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:splitify/ui/theme/app_colors.dart';

/// The Splitify mark (owner logo, 2026-11-29, S-510): two offset half-circles, the left one
/// purple -> blue and a little higher, the right one blue -> cyan and a little lower, each with a
/// lighter highlight band. Same paths and gradients as `assets/brand/logo.svg` and
/// `assets/brand/icon.svg`, drawn in the SVG's user space: the app icon tile is the 668-unit square
/// at (43, 66), which this painter fits into the shortest side of its box.
///
/// [color] paints a one-colour silhouette instead of the gradients (watermark, monochrome launcher
/// layer). With [background] the mark sits on the app icon's white rounded tile ([fullBleed]: the
/// whole square, for launcher layers that the launcher masks itself; [tileEdge]: a hairline round
/// the tile). [markScale] scales the mark about the tile centre (1 = app icon size).
class BrandMarkPainter extends CustomPainter {
  const BrandMarkPainter({
    this.color,
    this.background = false,
    this.fullBleed = false,
    this.markScale = 1,
    this.tileEdge,
  });

  /// One colour for the whole mark; null = the brand gradients.
  final Color? color;

  /// Paints the white tile behind the mark.
  final bool background;

  /// With [background]: fill the whole square instead of a rounded tile.
  final bool fullBleed;

  /// Size of the mark relative to the app icon (1 = as in `icon.svg`, 0 = no mark).
  final double markScale;

  /// With [background] (rounded): hairline colour round the tile.
  final Color? tileEdge;

  /// The app icon tile in SVG units, and its corner radius.
  static const tile = Rect.fromLTWH(43, 66, 668, 668);
  static const _tileRadius = Radius.circular(164);

  /// [markScale] at which the bare mark fills its box (it is 451 of the 668 tile tall; 456 keeps a
  /// hair of room for anti-aliasing).
  static const double fillScale = 668 / 456;

  static final Path _left = Path()
    ..moveTo(369, 177)
    ..cubicTo(258, 178, 166, 265, 166, 374)
    ..cubicTo(166, 480, 250, 566, 351, 572)
    ..quadraticBezierTo(381, 573, 381, 542)
    ..lineTo(381, 189)
    ..quadraticBezierTo(381, 177, 369, 177)
    ..close();

  static final Path _right = Path()
    ..moveTo(407, 238)
    ..cubicTo(510, 242, 590, 327, 590, 432)
    ..cubicTo(590, 536, 512, 622, 407, 627)
    ..quadraticBezierTo(396, 628, 396, 617)
    ..lineTo(397, 250)
    ..quadraticBezierTo(397, 238, 407, 238)
    ..close();

  static final Path _leftHighlight = Path.combine(
    PathOperation.intersect,
    Path()
      ..moveTo(160, 170)
      ..lineTo(390, 170)
      ..lineTo(390, 233)
      ..cubicTo(333, 265, 189, 352, 174, 406)
      ..lineTo(155, 395)
      ..close(),
    _left,
  );

  static final Path _rightHighlight = Path.combine(
    PathOperation.intersect,
    Path()
      ..moveTo(390, 230)
      ..lineTo(600, 230)
      ..lineTo(600, 372)
      ..cubicTo(574, 458, 484, 515, 396, 569)
      ..close(),
    _right,
  );

  static final _leftPaint = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(170, 480),
      const Offset(380, 295),
      AppPalette.brandLeft,
      const [0, 0.48, 1],
    );
  static final _leftHighlightPaint = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(170, 330),
      const Offset(380, 210),
      AppPalette.brandLeftHighlight,
    );
  static final _rightPaint = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(400, 620),
      const Offset(580, 325),
      AppPalette.brandRight,
      const [0, 0.55, 1],
    );
  static final _rightHighlightPaint = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(397, 500),
      const Offset(530, 270),
      AppPalette.brandRightHighlight,
    );

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / tile.width;
    canvas
      ..save()
      ..translate((size.width - tile.width * s) / 2, (size.height - tile.height * s) / 2)
      ..scale(s)
      ..translate(-tile.left, -tile.top);
    if (background) {
      final fill = Paint()..color = AppPalette.brandTile;
      if (fullBleed) {
        canvas.drawRect(tile, fill);
      } else {
        final rrect = RRect.fromRectAndRadius(tile, _tileRadius);
        canvas.drawRRect(rrect, fill);
        final edge = tileEdge;
        if (edge != null && s > 0) {
          canvas.drawRRect(
            rrect.deflate(0.5 / s),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1 / s
              ..color = edge,
          );
        }
      }
    }
    if (markScale > 0) {
      final c = tile.center;
      canvas
        ..translate(c.dx, c.dy)
        ..scale(markScale)
        ..translate(-c.dx, -c.dy);
      final solid = color;
      if (solid != null) {
        final paint = Paint()..color = solid;
        canvas
          ..drawPath(_left, paint)
          ..drawPath(_right, paint);
      } else {
        canvas
          ..drawPath(_left, _leftPaint)
          ..drawPath(_leftHighlight, _leftHighlightPaint)
          ..drawPath(_right, _rightPaint)
          ..drawPath(_rightHighlight, _rightHighlightPaint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(BrandMarkPainter old) =>
      old.color != color ||
      old.background != background ||
      old.fullBleed != fullBleed ||
      old.markScale != markScale ||
      old.tileEdge != tileEdge;
}
