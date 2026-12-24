import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../tokens/app_tokens.dart';

/// A column chart with a scrubbable selection.
///
/// The accent at full strength marks one bar: the one under the finger, or the
/// tallest when nothing is touched. A bar with no value keeps a stub, so the
/// row still reads as a calendar.
class BarSeriesChart extends StatelessWidget {
  /// One value per column, in axis order.
  final List<double> values;

  /// Label per column, empty for the ones that get none. Few enough of them to
  /// fit is up to the caller.
  final List<String> labels;

  /// The tallest column.
  final int? peakIndex;

  /// The column under the finger, if any.
  final int? selectedIndex;

  /// Fires with the column that was touched, or null when the touch landed
  /// outside the columns.
  final ValueChanged<int?> onSelect;

  final Color accent;

  /// Height of the plot area, excluding the label strip.
  final double height;

  const BarSeriesChart({
    super.key,
    required this.values,
    required this.onSelect,
    required this.accent,
    this.labels = const [],
    this.peakIndex,
    this.selectedIndex,
    this.height = AppTokens.chartHeightSmall,
  });

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return SizedBox(height: height);

    final labelStyle = AppTokens.axisLabel(context);
    final hasLabels = labels.isNotEmpty && labels.any((l) => l.isNotEmpty);

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        final count = values.length;

        int? indexFor(double dx) {
          final step = totalWidth / count;
          final index = (dx / step).floor();
          if (index < 0 || index >= count) return null;
          return index;
        }

        void report(Offset position) => onSelect(indexFor(position.dx));

        return SizedBox(
          height: hasLabels ? height + _labelStrip : height,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => report(details.localPosition),
            onTapUp: (_) => onSelect(null),
            onTapCancel: () => onSelect(null),
            onHorizontalDragStart: (details) => report(details.localPosition),
            onHorizontalDragUpdate: (details) => report(details.localPosition),
            onHorizontalDragEnd: (_) => onSelect(null),
            onHorizontalDragCancel: () => onSelect(null),
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.infinite,
                painter: _BarSeriesPainter(
                  values: values,
                  labels: labels,
                  peakIndex: peakIndex,
                  selectedIndex: selectedIndex,
                  plotHeight: height,
                  accent: accent,
                  emptyColor: AppTokens.surface(2),
                  labelStyle: labelStyle,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static const double _labelStrip = AppTokens.s5;
}

class _BarSeriesPainter extends CustomPainter {
  final List<double> values;
  final List<String> labels;
  final int? peakIndex;
  final int? selectedIndex;
  final double plotHeight;
  final Color accent;
  final Color emptyColor;
  final TextStyle labelStyle;

  _BarSeriesPainter({
    required this.values,
    required this.labels,
    required this.peakIndex,
    required this.selectedIndex,
    required this.plotHeight,
    required this.accent,
    required this.emptyColor,
    required this.labelStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final count = values.length;
    if (count == 0) return;

    final step = size.width / count;
    final gap = math.min(AppTokens.chartPlotGap, step / 4);
    final barWidth = math.min(step - gap, AppTokens.chartBarMaxWidth);
    final radius = Radius.circular(math.min(AppTokens.s1, barWidth / 2));
    final maxValue = values.fold<double>(0, math.max);
    final strong = selectedIndex ?? peakIndex;

    final bars = Paint();
    for (var i = 0; i < count; i++) {
      final empty = values[i] <= 0;
      final barHeight = empty
          ? _stub
          : math.max(_stub * 2, values[i] / maxValue * plotHeight);
      bars.color = i == strong
          ? accent
          : empty
              ? emptyColor
              : accent.withValues(alpha: AppTokens.chartRestAlpha);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(
            (i + 0.5) * step - barWidth / 2,
            plotHeight - barHeight,
            barWidth,
            barHeight,
          ),
          topLeft: radius,
          topRight: radius,
        ),
        bars,
      );
    }

    for (var i = 0; i < labels.length && i < count; i++) {
      if (labels[i].isEmpty) continue;
      final painter = TextPainter(
        text: TextSpan(text: labels[i], style: labelStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      painter.paint(
        canvas,
        Offset(
          ((i + 0.5) * step - painter.width / 2)
              .clamp(0.0, math.max(0.0, size.width - painter.width)),
          plotHeight + AppTokens.s2,
        ),
      );
      painter.dispose();
    }
  }

  static const double _stub = 2;

  @override
  bool shouldRepaint(covariant _BarSeriesPainter old) =>
      old.values != values ||
      old.labels != labels ||
      old.peakIndex != peakIndex ||
      old.selectedIndex != selectedIndex ||
      old.plotHeight != plotHeight ||
      old.accent != accent;
}
