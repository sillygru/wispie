import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../services/waveform_service.dart';
import 'waveform_seek_bar.dart';
import '../tokens/app_tokens.dart';

class WaveformProgressBar extends WaveformSeekBar {
  const WaveformProgressBar({
    super.key,
    required super.filename,
    required super.path,
    required super.total,
    required super.onSeek,
    super.positionStream,
    super.youtubeId,
  });

  @override
  ConsumerState<WaveformProgressBar> createState() =>
      _WaveformProgressBarState();
}

class _WaveformProgressBarState
    extends WaveformSeekBarState<WaveformProgressBar> {
  @override
  double get barStep => 3;

  @override
  Widget buildWaveform(BuildContext context, Size size) {
    return CustomPaint(
      size: size,
      painter: WaveformPainter(
        peaks: peaks,
        revealProgress: revealController.value,
        positionNotifier: positionNotifier,
        dragPositionNotifier: dragPositionNotifier,
        total: widget.total,
        color: Theme.of(context).colorScheme.primary,
      ),
      isComplex: true,
      willChange: false,
    );
  }

  @override
  Widget buildTimeLabels(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: WaveformTimeLabels(
        scrubAnimation: scrubAnimation,
        scrubDelta: scrubDelta,
        dragPosition: dragPositionNotifier,
        position: positionNotifier,
        total: widget.total,
        formattedTotal: formattedTotalTime,
        style: labelStyle,
        chipBuilder: _buildDeltaChip,
      ),
    );
  }

  Widget _buildDeltaChip(BuildContext context, int delta) {
    final color = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 1),
      ),
      child: Text(
        context.l10n.waveformDeltaSeconds('${delta >= 0 ? '+' : ''}$delta'),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// Collapses the samples under one bar. Mostly the mean, so a bar reflects the
/// section's loudness rather than its single loudest instant, with some of the
/// peak kept so short hits still show.
double waveformSliceAmplitude(List<double> data, int start, int end) {
  if (start >= data.length) return 0;
  final sliceEnd = math.max(start + 1, math.min(end, data.length));
  var sum = 0.0;
  var peak = 0.0;
  for (var s = start; s < sliceEnd; s++) {
    final v = data[s];
    sum += v;
    if (v > peak) peak = v;
  }
  final mean = sum / (sliceEnd - start);
  return 0.65 * mean + 0.35 * peak;
}

final Expando<({int bars, double height, List<double> heights})> _barHeights =
    Expando();

/// Every bar's resting height for [bars] bars over [peaks], kept until the
/// layout changes: the painters run per frame, the shape changes per track.
List<double> waveformBarHeights(List<double> peaks, int bars, double height) {
  final hit = _barHeights[peaks];
  if (hit != null && hit.bars == bars && hit.height == height) {
    return hit.heights;
  }
  final samples = WaveformService.targetWaveformSamples;
  final heights = List<double>.generate(
    bars,
    (i) => calculateWaveformBarHeight(
      waveformSliceAmplitude(
        peaks,
        ((i / bars) * samples).floor(),
        (((i + 1) / bars) * samples).ceil(),
      ),
      height,
    ),
    growable: false,
  );
  _barHeights[peaks] = (bars: bars, height: height, heights: heights);
  return heights;
}

double calculateWaveformBarHeight(double amplitude, double height) {
  final shapedAmplitude = calibrateWaveformAmplitude(amplitude);
  return math.max(1.0, shapedAmplitude * height * 0.72);
}

/// Bars arrive already normalised to the track's dynamic range; the exponent
/// widens the gap between loud and quiet sections so they read at a glance.
double calibrateWaveformAmplitude(double amplitude) {
  if (amplitude <= 0) return 0;
  final a = amplitude.clamp(0.0, 1.0);
  return 0.1 + 0.9 * math.pow(a, 1.35);
}

class WaveformPainter extends CustomPainter {
  final List<double>? peaks;
  final double revealProgress;
  final ValueNotifier<Duration> positionNotifier;
  final ValueNotifier<double?> dragPositionNotifier;
  final Duration total;
  final Color color;

  WaveformPainter({
    required this.peaks,
    required this.revealProgress,
    required this.positionNotifier,
    required this.dragPositionNotifier,
    required this.total,
    required this.color,
  }) : super(
          repaint: Listenable.merge([positionNotifier, dragPositionNotifier]),
        );

  @override
  void paint(Canvas canvas, Size size) {
    const barWidth = 2.0;
    const spacing = 1.0;
    final totalBarsCount = (size.width / (barWidth + spacing)).floor();
    if (totalBarsCount <= 0) return;

    final paint = Paint()
      ..style = PaintingStyle.fill
      ..strokeCap = StrokeCap.round;

    final double progress;
    if (dragPositionNotifier.value != null) {
      progress = dragPositionNotifier.value!;
    } else {
      progress = total.inMilliseconds > 0
          ? (positionNotifier.value.inMilliseconds / total.inMilliseconds)
              .clamp(0.0, 1.0)
          : 0.0;
    }

    final inactiveColor = AppTokens.fgPrimary.withValues(alpha: 0.18);
    const compressedBarHeight = 2.5;

    final barOffset = 2.35 / totalBarsCount;
    final adjustedProgress = (progress - barOffset).clamp(0.0, 1.0);
    final progressBarIndex = adjustedProgress * totalBarsCount;

    final peakData = peaks;
    final hasPeaks = peakData != null && peakData.isNotEmpty;
    final frontSpan = 3.0 / totalBarsCount;

    final barHeights = hasPeaks
        ? waveformBarHeights(peakData, totalBarsCount, size.height)
        : null;
    for (var i = 0; i < totalBarsCount; i++) {
      final barFraction = (i + 0.5) / totalBarsCount;

      // Reveal factor: 0.0 (compressed baseline) -> 1.0 (fully expanded peak)
      final double revealFactor;
      if (revealProgress <= 0.0 || !hasPeaks) {
        revealFactor = 0.0;
      } else if (revealProgress >= 1.0) {
        revealFactor = 1.0;
      } else if (barFraction >= revealProgress) {
        revealFactor = 0.0;
      } else if (barFraction <= revealProgress - frontSpan) {
        revealFactor = 1.0;
      } else {
        final edgeDelta = (revealProgress - barFraction) / frontSpan;
        revealFactor =
            (edgeDelta * edgeDelta * (3.0 - 2.0 * edgeDelta)).clamp(0.0, 1.0);
      }

      final double targetHeight;
      if (hasPeaks) {
        targetHeight = barHeights![i];
      } else {
        targetHeight = compressedBarHeight;
      }

      final barHeight =
          ui.lerpDouble(compressedBarHeight, targetHeight, revealFactor)!;

      final distanceFromProgress = (i - progressBarIndex).abs();
      final isActive = i < progressBarIndex;

      final Color baseColor;
      if (distanceFromProgress >= 2) {
        baseColor = isActive ? color : inactiveColor;
      } else {
        final colorIntensity = isActive ? 1.0 : (2 - distanceFromProgress) / 2;
        baseColor = Color.lerp(inactiveColor, color, colorIntensity)!;
      }

      // Subtle opacity scaling for compressed bars ahead of the generation front
      final double alphaScale = ui.lerpDouble(0.65, 1.0, revealFactor)!;
      paint.color = baseColor.withValues(
          alpha: (baseColor.a * alphaScale).clamp(0.0, 1.0));

      final x = i * (barWidth + spacing) + spacing / 2;
      final y = (size.height - barHeight) / 2;

      canvas.drawRRect(
        RRect.fromLTRBR(
          x,
          y,
          x + barWidth,
          y + barHeight,
          const Radius.circular(1.2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant WaveformPainter oldDelegate) {
    return oldDelegate.peaks != peaks ||
        oldDelegate.revealProgress != revealProgress ||
        oldDelegate.color != color ||
        oldDelegate.total != total;
  }
}
