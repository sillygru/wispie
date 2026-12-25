import 'package:flutter/material.dart';

/// Draws a slider as a row of small ticks, like the waveform in the player.
/// The ticks up to the value are lit and a taller one marks it.
class TickSliderTrack extends SliderTrackShape {
  const TickSliderTrack();

  static const double height = 13;
  static const double _tick = 2.5;
  static const double _pitch = 5.6;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final double track = sliderTheme.trackHeight ?? height;
    return Rect.fromLTWH(
      offset.dx,
      offset.dy + (parentBox.size.height - track) / 2,
      parentBox.size.width,
      track,
    );
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final Rect rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    Color shade(Color? off, Color? on) =>
        Color.lerp(off, on, enableAnimation.value) ?? Colors.transparent;
    final Paint lit = Paint()
      ..color = shade(
          sliderTheme.disabledActiveTrackColor, sliderTheme.activeTrackColor);
    final Paint rest = Paint()
      ..color = shade(sliderTheme.disabledInactiveTrackColor,
          sliderTheme.inactiveTrackColor);
    final int count = (rect.width / _pitch).floor();
    if (count < 2) return;
    final double step = (rect.width - _tick) / (count - 1);
    final bool ltr = textDirection == TextDirection.ltr;
    for (var i = 0; i < count; i++) {
      final double x = rect.left + step * i;
      final double middle = x + _tick / 2;
      // The thumb's own tick stands here.
      if ((middle - thumbCenter.dx).abs() < _pitch * 0.6) continue;
      final bool before =
          ltr ? middle < thumbCenter.dx : middle > thumbCenter.dx;
      context.canvas.drawRRect(
        RRect.fromLTRBR(
          x,
          rect.top,
          x + _tick,
          rect.bottom,
          const Radius.circular(_tick / 2),
        ),
        before ? lit : rest,
      );
    }
  }
}

class TickSliderThumb extends SliderComponentShape {
  const TickSliderThumb();

  static const Size _rest = Size(3.5, 25);
  static const double _grown = 6;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size(_rest.width, _rest.height + _grown);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center,
          width: _rest.width,
          height: _rest.height + _grown * activationAnimation.value,
        ),
        Radius.circular(_rest.width / 2),
      ),
      Paint()
        ..color = Color.lerp(
              sliderTheme.disabledThumbColor,
              sliderTheme.thumbColor,
              enableAnimation.value,
            ) ??
            Colors.transparent,
    );
  }
}
