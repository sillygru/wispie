import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/services/spectrum_bars.dart';
import '../../l10n/l10n.dart';
import '../../providers/providers.dart';
import '../tokens/player_tokens.dart';
import 'spectrum_controller.dart';
import 'waveform_progress_bar.dart';
import 'waveform_seek_bar.dart';

/// A sound-reactive progress bar driven by the offline beat analysis pipeline
/// and real-time [SpectrumController].
///
/// Combines the full track waveform peaks with live frequency response across
/// 4 bands (bass, lowMid, mid, air) and beat dynamics.
class ReactiveWaveformProgressBar extends WaveformSeekBar {
  const ReactiveWaveformProgressBar({
    super.key,
    required super.filename,
    required super.path,
    required super.total,
    required super.onSeek,
    super.positionStream,
    super.youtubeId,
  });

  @override
  ConsumerState<ReactiveWaveformProgressBar> createState() =>
      _ReactiveWaveformProgressBarState();
}

class _ReactiveWaveformProgressBarState
    extends WaveformSeekBarState<ReactiveWaveformProgressBar> {
  SpectrumController? _spectrumController;
  bool _subscribedToSpectrum = false;

  @override
  double get barStep => 4;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _spectrumController ??= ref.read(spectrumControllerProvider);
    _syncSpectrumSubscription();
  }

  void _syncSpectrumSubscription() {
    final active = TickerMode.valuesOf(context).enabled && appActive && mounted;
    if (_subscribedToSpectrum == active) return;
    _subscribedToSpectrum = active;
    final controller = _spectrumController;
    if (controller == null) return;
    if (active) {
      controller
        ..addListener(_onSpectrumFrame)
        ..retainFullRate();
    } else {
      controller
        ..releaseFullRate()
        ..removeListener(_onSpectrumFrame);
    }
  }

  void _onSpectrumFrame() {
    // CustomPainter handles repainting via Listenable; subscription ensures
    // SpectrumController ticker keeps ticking while visible.
  }

  @override
  void onActiveChanged() => _syncSpectrumSubscription();

  @override
  void dispose() {
    if (_subscribedToSpectrum) {
      _spectrumController
        ?..releaseFullRate()
        ..removeListener(_onSpectrumFrame);
      _subscribedToSpectrum = false;
    }
    super.dispose();
  }

  @override
  Widget buildWaveform(BuildContext context, Size size) {
    final colorScheme = Theme.of(context).colorScheme;
    return CustomPaint(
      size: size,
      painter: ReactiveWaveformPainter(
        controller: _spectrumController,
        peaks: peaks,
        revealProgress: revealController.value,
        positionNotifier: positionNotifier,
        dragPositionNotifier: dragPositionNotifier,
        total: widget.total,
        primaryColor: colorScheme.primary,
        accentColor: colorScheme.secondary,
        inactiveColor: colorScheme.onSurface.withValues(alpha: 0.16),
      ),
    );
  }

  @override
  Widget buildTimeLabels(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: PlayerTokens.s1),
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
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2.5),
      decoration: BoxDecoration(
        color: colorScheme.primary,
        borderRadius: PlayerTokens.brSm,
      ),
      child: Text(
        _deltaText(context, delta),
        style: TextStyle(
          color: colorScheme.onPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  static String _deltaText(BuildContext context, int delta) {
    if (delta == 0) return context.l10n.waveformDeltaZero;
    final sign = delta > 0 ? '+' : '-';
    final seconds = delta.abs();
    if (seconds < 60) {
      return context.l10n.waveformDeltaSeconds('$sign$seconds');
    }
    return context.l10n.waveformDeltaMinutes(
      '$sign${seconds ~/ 60}',
      (seconds % 60).toString().padLeft(2, '0'),
    );
  }
}

/// Custom painter for the sound-reactive progress bar.
///
/// Draws:
///  * Track waveform bars with amplitude calibration.
///  * Beat and bass reactive height punch on the active playback track.
///  * Integrated 4-band spectrum cursor (bass, low-mid, mid, air) at the playhead.
///  * Solid color blocking without gradients or borders.
class ReactiveWaveformPainter extends CustomPainter {
  final SpectrumController? controller;
  final List<double>? peaks;
  final double revealProgress;
  final ValueNotifier<Duration> positionNotifier;
  final ValueNotifier<double?> dragPositionNotifier;
  final Duration total;
  final Color primaryColor;
  final Color accentColor;
  final Color inactiveColor;

  ReactiveWaveformPainter({
    required this.controller,
    required this.peaks,
    required this.revealProgress,
    required this.positionNotifier,
    required this.dragPositionNotifier,
    required this.total,
    required this.primaryColor,
    required this.accentColor,
    required this.inactiveColor,
  }) : super(
          repaint: Listenable.merge([
            if (controller != null) controller,
            positionNotifier,
            dragPositionNotifier,
          ]),
        );

  @override
  void paint(Canvas canvas, Size size) {
    const barWidth = 2.4;
    const spacing = 1.6;
    const step = barWidth + spacing;
    final totalBarsCount = (size.width / step).floor();
    if (totalBarsCount <= 0) return;

    final double progress;
    if (dragPositionNotifier.value != null) {
      progress = dragPositionNotifier.value!;
    } else {
      progress = total.inMilliseconds > 0
          ? (positionNotifier.value.inMilliseconds / total.inMilliseconds)
              .clamp(0.0, 1.0)
          : 0.0;
    }

    final playheadBarIndex = progress * totalBarsCount;
    final peakData = peaks;
    final hasPeaks = peakData != null && peakData.isNotEmpty;
    const compressedBarHeight = 2.5;
    final frontSpan = 3.0 / totalBarsCount;

    // Read real-time frequency spectrum from the controller
    final double bass;
    final double lowMid;
    final double mid;
    final double air;
    if (controller != null &&
        controller!.levels.length >= SpectrumBars.barCount) {
      bass = controller!.levels[0];
      lowMid = controller!.levels[1];
      mid = controller!.levels[2];
      air = controller!.levels[3];
    } else {
      bass = SpectrumBars.floor;
      lowMid = SpectrumBars.floor;
      mid = SpectrumBars.floor;
      air = SpectrumBars.floor;
    }

    // Dynamic audio energy factors
    final beatEnergy = (bass * 0.5 + lowMid * 0.3 + mid * 0.15 + air * 0.05);
    final isPlayingNow = controller?.isSynced ?? false || beatEnergy > 0.1;

    final paint = Paint()..style = PaintingStyle.fill;
    const radius = Radius.circular(barWidth / 2);

    final isScrubbing = dragPositionNotifier.value != null;

    const clusterBarWidth = 2.8;
    const clusterGap = 1.4;
    const totalClusterWidth = 4 * clusterBarWidth + 3 * clusterGap;
    final playheadX = (playheadBarIndex * step).clamp(0.0, size.width);
    final clusterLeft = (playheadX - totalClusterWidth / 2)
        .clamp(0.0, size.width - totalClusterWidth);
    final clusterRight = clusterLeft + totalClusterWidth;

    final barHeights = hasPeaks
        ? waveformBarHeights(peakData, totalBarsCount, size.height)
        : null;
    for (var i = 0; i < totalBarsCount; i++) {
      final x = i * step + spacing / 2;
      final xRight = x + barWidth;

      // Skip painting background bar if fully within the 4-band playhead cluster window
      if (xRight > clusterLeft && x < clusterRight) {
        continue;
      }

      // Smooth edge fade for bars immediately bordering the cluster to avoid hard cut flickers
      double edgeFade = 1.0;
      if (x < clusterLeft && xRight > clusterLeft - spacing) {
        edgeFade = ((clusterLeft - xRight) / spacing).clamp(0.0, 1.0);
      } else if (x > clusterRight && x < clusterRight + spacing) {
        edgeFade = ((x - clusterRight) / spacing).clamp(0.0, 1.0);
      }

      final barFraction = (i + 0.5) / totalBarsCount;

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

      final double baseHeight =
          ui.lerpDouble(compressedBarHeight, targetHeight, revealFactor)!;

      final distanceFromPlayhead = (i - playheadBarIndex).abs();
      final isActive = i < playheadBarIndex;

      // Clean rhythm response: active track pulses with beat & bass,
      // smoothly lifting into the playhead without traveling sine wave ripples.
      // Unplayed track stays steady and calm.
      double dynamicScale = 1.0;
      if (isPlayingNow && !isScrubbing && isActive) {
        final proximity = (1.0 - (distanceFromPlayhead / 4.0)).clamp(0.0, 1.0);
        final leadIn = proximity * proximity * 0.06 * bass;
        dynamicScale = 1.0 + 0.08 * beatEnergy + 0.04 * bass + leadIn;
      }
      // Scrubbing magnifies the bars under the finger so the seek point is
      // easy to read without a separate thumb.
      // Spill-over: bars flanking the cursor cluster pick up a falloff of
      // the nearest band (bass on the played side, air on the unplayed
      // side), so the cursor's motion bleeds softly into the waveform.
      double spill = 0.0;
      if (isPlayingNow && !isScrubbing) {
        final double edgeGap = isActive
            ? (clusterLeft - xRight) / step
            : (x - clusterRight) / step;
        final double falloff = math.exp(-(edgeGap * edgeGap) / 6.0);
        spill = falloff * (isActive ? bass : air).clamp(0.0, 1.0);
        dynamicScale += 0.45 * spill;
      }
      if (isScrubbing) {
        final lens =
            math.exp(-(distanceFromPlayhead * distanceFromPlayhead) / 40);
        dynamicScale *= 1.0 + 0.5 * lens;
      }

      final finalHeight = (baseHeight * dynamicScale)
          .clamp(compressedBarHeight, size.height * 0.94);

      // Played bars warm into the accent as they approach the playhead, a
      // short trail behind the cursor rather than a hard colour step.
      final Color barColor;
      if (isActive) {
        final trail = (1.0 - distanceFromPlayhead / 14.0).clamp(0.0, 1.0);
        barColor = Color.lerp(primaryColor, accentColor, trail * trail * 0.9)!;
      } else {
        barColor = Color.lerp(inactiveColor, accentColor, 0.5 * spill)!;
      }

      final double alphaScale = ui.lerpDouble(0.65, 1.0, revealFactor)!;
      paint.color = barColor.withValues(
        alpha: (barColor.a * alphaScale * edgeFade).clamp(0.0, 1.0),
      );
      final y = (size.height - finalHeight) / 2;

      canvas.drawRRect(
        RRect.fromLTRBR(
          x,
          y,
          x + barWidth,
          y + finalHeight,
          radius,
        ),
        paint,
      );
    }

    // Integrated 4-band spectrum cursor at the exact playhead position
    _paintPlayheadVisualizer(
      canvas: canvas,
      size: size,
      centerX: playheadX,
      startX: clusterLeft,
      levels: [bass, lowMid, mid, air],
      accentColor: accentColor,
      isScrubbing: isScrubbing,
    );
  }

  void _paintPlayheadVisualizer({
    required Canvas canvas,
    required Size size,
    required double centerX,
    required double startX,
    required List<double> levels,
    required Color accentColor,
    required bool isScrubbing,
  }) {
    const clusterBarWidth = 2.8;
    const clusterGap = 1.4;

    final paint = Paint()..color = accentColor;
    const barRadius = Radius.circular(clusterBarWidth / 2);

    // Soft bloom behind the cursor that breathes with the music.
    final energy = isScrubbing
        ? 0.6
        : (levels[0] * 0.45 +
                levels[1] * 0.3 +
                levels[2] * 0.15 +
                levels[3] * 0.1)
            .clamp(0.0, 1.0);
    const clusterWidth = 4 * clusterBarWidth + 3 * clusterGap;
    final glowH = size.height * (0.35 + 0.55 * energy);
    canvas.drawRRect(
      RRect.fromLTRBR(
        startX - 3,
        (size.height - glowH) / 2,
        startX + clusterWidth + 3,
        (size.height + glowH) / 2,
        const Radius.circular(6),
      ),
      Paint()
        ..color = accentColor.withValues(alpha: 0.18 + 0.32 * energy)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 + 5 * energy),
    );

    for (var b = 0; b < 4; b++) {
      final level = levels[b].clamp(SpectrumBars.floor, 1.0);
      final double barH;
      if (isScrubbing) {
        barH = (b == 1 || b == 2) ? size.height * 0.52 : size.height * 0.36;
      } else {
        barH = math.max(6.0, level * size.height * 0.88);
      }
      final bx = startX + b * (clusterBarWidth + clusterGap);
      final by = (size.height - barH) / 2;

      canvas.drawRRect(
        RRect.fromLTRBR(
          bx,
          by,
          bx + clusterBarWidth,
          by + barH,
          barRadius,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant ReactiveWaveformPainter oldDelegate) {
    return oldDelegate.peaks != peaks ||
        oldDelegate.revealProgress != revealProgress ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.inactiveColor != inactiveColor ||
        oldDelegate.total != total;
  }
}
