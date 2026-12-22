import 'motion_math.dart';

/// `1` for next, `-1` for previous, null to spring back. A quick flick wins
/// without distance; a slow drag wins without speed.
int? decideCarouselSwipe({
  required double progress,
  required double velocity,
  required double extent,
  required bool canGoNext,
  required bool canGoPrevious,
  double commitRatio = 0.28,
  double flingVelocityRatio = 1.1,
  double minFlingVelocity = 700,
  double maxFlingVelocity = 1100,
}) {
  if (progress == 0) return null;
  final double fling = (extent * flingVelocityRatio)
      .clamp(minFlingVelocity, maxFlingVelocity)
      .toDouble();
  final int direction = progress < 0 ? 1 : -1;
  final bool flick = velocity.abs() >= fling && velocity.sign == progress.sign;
  final bool far = progress.abs() >= commitRatio;
  if (!flick && !far) return null;
  if (direction > 0 && !canGoNext) return null;
  if (direction < 0 && !canGoPrevious) return null;
  return direction;
}

/// Travel for one carousel slot. A [parallax] above 1 makes the incoming slot
/// move faster than the finger, so the outgoing card reads as further away.
double carouselSlotTravel({
  required double progress,
  required double width,
  required int direction,
  double parallax = 1,
}) {
  final double p = clamp01(progress.abs());
  return direction * width * p * parallax;
}
