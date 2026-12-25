import 'package:flutter/material.dart';
import 'package:path_parsing/path_parsing.dart';

import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';

/// Where part [part] of a glyph is at [t], in the glyph's 24-unit box. Null
/// leaves it where it is drawn. A pose is held at 1 once its motion ends.
typedef GlyphPose = Matrix4? Function(int part, double t);

/// Renders an [AppIconData] with the ergonomics of Flutter's [Icon]: size and
/// colour fall back to the ambient [IconTheme].
///
/// This is the only place that draws glyphs. The Hugeicons widget is not used:
/// it builds and parses the glyph again for every colour.
class AppIcon extends StatelessWidget {
  final AppIconData icon;
  final double? size;
  final Color? color;
  final double? strokeWidth;
  final String? semanticLabel;

  /// Moves the glyph's parts while [motion] runs. Set both or neither.
  final GlyphPose? pose;
  final Animation<double>? motion;

  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.strokeWidth,
    this.semanticLabel,
    this.pose,
    this.motion,
  }) : assert((pose == null) == (motion == null));

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final base = color ?? iconTheme.color ?? AppTokens.fgPrimary;
    // Preserve the caller's alpha (e.g. AppTokens.fgTertiary at 0.42); only
    // fold in IconTheme.opacity when it is explicitly set, matching [Icon].
    final opacity = iconTheme.opacity;
    final resolvedColor = opacity == null
        ? base
        : base.withValues(alpha: (base.a * opacity).clamp(0.0, 1.0));
    final double side = size ?? iconTheme.size ?? AppTokens.iconMd;
    final Widget glyph = CustomPaint(
      size: Size.square(side),
      painter: _GlyphPainter(
        strokes: _strokesOf(icon),
        color: resolvedColor,
        strokeWidth: strokeWidth ?? AppTokens.iconStroke,
        pose: pose,
        motion: motion,
      ),
    );
    final String? label = semanticLabel;
    return label == null
        ? glyph
        : Semantics(label: label, image: true, child: glyph);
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
enum _Role { stroke, solid, line, cut, blush }

/// One part of a glyph, in its 24-unit box.
class _Stroke {
  final Path path;
  final StrokeCap cap;
  final StrokeJoin join;
  final _Role role;

  /// Set only on parts that keep a width of their own.
  final double width;

  const _Stroke(this.path, this.cap, this.join, this.role, this.width);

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
      case 'rect':
        path.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              number('x'),
              number('y'),
              number('width'),
              number('height'),
            ),
            Radius.circular(number('rx')),
          ),
        );
      default:
        assert(false, 'AppIcon cannot draw <$tag>');
    }
    final String? named = attributes['role'] as String?;
    if (named != null) {
      return _Stroke(
        path,
        StrokeCap.round,
        StrokeJoin.round,
        _Role.values.byName(named),
        double.tryParse('${attributes['strokeWidth']}') ?? 0,
      );
    }
    return _Stroke(
      path,
      attributes['strokeLinecap'] == 'round' ? StrokeCap.round : StrokeCap.butt,
      attributes['strokeLinejoin'] == 'round'
          ? StrokeJoin.round
          : StrokeJoin.miter,
      _Role.stroke,
      0,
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
  final GlyphPose? pose;
  final Animation<double>? motion;

  _GlyphPainter({
    required this.strokes,
    required this.color,
    required this.strokeWidth,
    this.pose,
    this.motion,
  }) : super(repaint: motion);

  static const double _box = 24;

  @override
  void paint(Canvas canvas, Size size) {
    // Parts overlap, so a faint glyph is drawn solid and faded as a whole.
    final bool layered =
        color.a < 1 || strokes.any((part) => part.role == _Role.cut);
    if (layered) {
      canvas.saveLayer(
        // A posed part may leave the box.
        (Offset.zero & size).inflate(pose == null ? 2 : size.width / 2),
        Paint()..color = Color.from(alpha: color.a, red: 0, green: 0, blue: 0),
      );
    } else {
      canvas.save();
    }
    canvas.scale(size.width / _box, size.height / _box);
    final Color solid = color.withValues(alpha: 1);
    for (final (index, part) in strokes.indexed) {
      final Matrix4? moved = pose?.call(index, motion!.value);
      if (moved != null) {
        canvas
          ..save()
          ..transform(moved.storage);
      }
      final Paint paint = Paint()
        ..strokeCap = part.cap
        ..strokeJoin = part.join
        ..color = part.role == _Role.blush ? AppTokens.blush : solid;
      switch (part.role) {
        case _Role.stroke:
        case _Role.line:
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = part.role == _Role.line ? part.width : strokeWidth;
          canvas.drawPath(part.path, paint);
        case _Role.cut:
          canvas.drawPath(part.path, paint..blendMode = BlendMode.dstOut);
        case _Role.solid:
        case _Role.blush:
          canvas.drawPath(part.path, paint);
          if (part.width > 0) {
            paint
              ..style = PaintingStyle.stroke
              ..strokeWidth = part.width;
            canvas.drawPath(part.path, paint);
          }
      }
      if (moved != null) canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) =>
      oldDelegate.strokes != strokes ||
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.pose != pose ||
      oldDelegate.motion != motion;
}
