import 'package:flutter/material.dart';

import '../motion/motion.dart';
import '../tokens/app_palette.dart';

/// The app-wide backdrop.
///
/// The page colour, lit by the cover's hue at the top of the screen and settled
/// before the middle, so content below sits on one flat tone.
///
/// [colorOverride] and [intensity] are kept so existing call sites compile.
class AmbientLayer extends StatelessWidget {
  /// Ignored. Kept so callers that used to tint the bloom still compile.
  final Color? colorOverride;

  /// Ignored. Kept so callers that used to scale the bloom still compile.
  final double intensity;

  const AmbientLayer({
    super.key,
    this.colorOverride,
    this.intensity = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return RepaintBoundary(
      child: AnimatedContainer(
        duration: MotionPolicy.of(context).duration(MotionTokens.slow),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              palette.pageTop,
              Color.lerp(palette.pageTop, palette.page, 0.6)!,
              palette.page,
            ],
            stops: const [0, 0.28, 0.6],
          ),
        ),
      ),
    );
  }
}

/// Wraps [child] over the [AmbientLayer]. Kept as the drop-in the root shell
/// uses; sub-screens reach for `AmbientScaffold` instead.
class AmbientBackground extends StatelessWidget {
  final Widget child;
  final Color? colorOverride;

  const AmbientBackground({
    super.key,
    required this.child,
    this.colorOverride,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: AmbientLayer(colorOverride: colorOverride)),
        child,
      ],
    );
  }
}
