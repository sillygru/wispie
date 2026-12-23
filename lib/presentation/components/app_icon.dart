import 'package:flutter/material.dart';
import 'package:path_parsing/path_parsing.dart';

import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';

/// Renders an [AppIconData] (a Hugeicons SVG glyph) with the ergonomics of
/// Flutter's [Icon]: size and colour fall back to the ambient [IconTheme], so
/// it drops into `IconButton`, `ListTile.leading`, buttons and rows unchanged.
///
/// This is the *only* place that draws the icon package's glyphs. Everything
/// else uses `AppIcon(AppIcons.something)`. The package's own widget is not
/// used: it writes the colour into an SVG string, so each new colour builds and
/// parses the glyph again, and shows nothing until that is done.
///
/// [strokeWidth] is the app's emphasis lever: a selected or active glyph asks
/// for a heavier stroke so icon weight echoes the layered-depth language, the
/// same way a raised surface reads heavier than the canvas. It defaults to
/// [AppTokens.iconStroke] rather than the glyph's baked-in hairline — that
/// default is what keeps every icon in the app on one weight, and what pairs
/// them with the type ramp. Pass [AppTokens.iconStrokeEmphasis] for active
/// states.
class AppIcon extends StatelessWidget {
  final AppIconData icon;
  final double? size;
  final Color? color;
  final double? strokeWidth;

  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.strokeWidth,
  });

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final base = color ?? iconTheme.color ?? Colors.white;
    // Preserve the caller's alpha (e.g. AppTokens.fgTertiary at 0.42); only
    // fold in IconTheme.opacity when it is explicitly set, matching [Icon].
    final opacity = iconTheme.opacity;
    final resolvedColor = opacity == null
        ? base
        : base.withValues(alpha: (base.a * opacity).clamp(0.0, 1.0));
    final double side = size ?? iconTheme.size ?? AppTokens.iconMd;
    return CustomPaint(
      size: Size.square(side),
      painter: _GlyphPainter(
        strokes: _strokesOf(icon),
        color: resolvedColor,
        strokeWidth: strokeWidth ?? AppTokens.iconStroke,
      ),
    );
  }

  /// Parsed once per glyph, whatever its colour, size or weight.
  static final Map<AppIconData, List<_Stroke>> _parsed = Map.identity();

  static List<_Stroke> _strokesOf(AppIconData icon) => _parsed[icon] ??= [
        for (final element in icon)
          _Stroke.parse(
            element[0] as String,
            element[1] as Map<String, dynamic>,
          ),
      ];
}

/// One line of a glyph, in its 24-unit box.
class _Stroke {
  final Path path;
  final StrokeCap cap;
  final StrokeJoin join;

  const _Stroke(this.path, this.cap, this.join);

  factory _Stroke.parse(String tag, Map<String, dynamic> attributes) {
    double number(String key) => double.parse(attributes[key].toString());
    Rect oval(double rx, double ry) => Rect.fromCenter(
          center: Offset(number('cx'), number('cy')),
          width: rx * 2,
          height: ry * 2,
        );

    final Path path = Path();
    switch (tag) {
      case 'path':
        writeSvgPathDataToPath(attributes['d'] as String, _PathWriter(path));
      case 'circle':
        path.addOval(oval(number('r'), number('r')));
      case 'ellipse':
        path.addOval(oval(number('rx'), number('ry')));
      default:
        assert(false, 'AppIcon cannot draw <$tag>');
    }
    return _Stroke(
      path,
      attributes['strokeLinecap'] == 'round' ? StrokeCap.round : StrokeCap.butt,
      attributes['strokeLinejoin'] == 'round'
          ? StrokeJoin.round
          : StrokeJoin.miter,
    );
  }
}

class _PathWriter extends PathProxy {
  final Path path;

  _PathWriter(this.path);

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);

  @override
  void lineTo(double x, double y) => path.lineTo(x, y);

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) =>
      path.cubicTo(x1, y1, x2, y2, x3, y3);

  @override
  void close() => path.close();
}

class _GlyphPainter extends CustomPainter {
  final List<_Stroke> strokes;
  final Color color;
  final double strokeWidth;

  const _GlyphPainter({
    required this.strokes,
    required this.color,
    required this.strokeWidth,
  });

  static const double _box = 24;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = color;
    canvas
      ..save()
      ..scale(size.width / _box, size.height / _box);
    for (final stroke in strokes) {
      paint
        ..strokeCap = stroke.cap
        ..strokeJoin = stroke.join;
      canvas.drawPath(stroke.path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) =>
      oldDelegate.strokes != strokes ||
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth;
}
