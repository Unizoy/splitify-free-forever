import 'package:flutter/widgets.dart';
import 'package:splitify/ui/painters/brand_mark_painter.dart';
import 'package:splitify/ui/theme/theme.dart';

/// The Splitify mark as a widget: on the app icon's white rounded tile ([tile], with a hairline
/// edge so it reads on light surfaces, S-511) or bare, filling its box. [color] draws a one-colour
/// silhouette instead of the brand gradients.
class BrandMark extends StatelessWidget {
  const BrandMark({this.size = 48, this.tile = false, this.color, super.key});

  final double size;
  final bool tile;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: BrandMarkPainter(
          background: tile,
          color: color,
          tileEdge: tile ? AppPalette.brandTileEdge : null,
          markScale: tile ? 1 : BrandMarkPainter.fillScale,
        ),
      ),
    );
  }
}
