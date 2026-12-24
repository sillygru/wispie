import 'package:flutter/material.dart';

import '../../tokens/app_tokens.dart';

/// A labelled share, drawn as a meter: a recessed track with an accent fill.
///
/// Fills from the left as the data loads rather than snapping in — a number
/// that grows into place reads as a measurement being taken, which is what it
/// is, and it costs one implicit animation.
class ShareMeter extends StatelessWidget {
  final String label;
  final String value;

  /// 0..1. Values outside the range are clamped rather than rejected: an
  /// over-100% ratio should still render as a full meter.
  final double share;
  final Color accent;

  /// Overrides the fill for figures that are not "more is better" — a skip
  /// rate fills in warning, not in the accent.
  final Color? fill;

  const ShareMeter({
    super.key,
    required this.label,
    required this.value,
    required this.share,
    required this.accent,
    this.fill,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTokens.rowTitle(context),
              ),
            ),
            const SizedBox(width: AppTokens.s2),
            Text(value, style: AppTokens.meta(context)),
          ],
        ),
        const SizedBox(height: AppTokens.s2),
        _MeterTrack(share: share, accent: fill ?? accent),
      ],
    );
  }
}

class _MeterTrack extends StatelessWidget {
  final double share;
  final Color accent;

  const _MeterTrack({required this.share, required this.accent});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: share.clamp(0.0, 1.0)),
          duration: AppTokens.dSlow,
          curve: AppTokens.cStandard,
          builder: (context, value, _) {
            return SizedBox(
              height: AppTokens.chartBarHeight,
              child: Stack(
                children: [
                  // A well, not a surface: a track is something the fill sits
                  // *inside*, so it recedes.
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppTokens.wellFill,
                        borderRadius: AppTokens.brPill,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: constraints.maxWidth * value,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: AppTokens.brPill,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
