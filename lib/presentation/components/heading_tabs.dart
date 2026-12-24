import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../motion/motion.dart';
import '../tokens/player_tokens.dart';

/// Two or three views of one page, picked by their headings. The open one is a
/// normal page heading, the rest wait beside it in grey.
class HeadingTabs extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Defaults to the heading of a pane.
  final TextStyle? style;

  /// Where the pages below are, when they can be swiped. The headings then
  /// light up with the finger instead of after it.
  final ValueListenable<double>? position;

  const HeadingTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.style,
    this.position,
  });

  Widget _label(BuildContext context, int i) {
    final TextStyle base = style ?? PlayerTokens.paneTitle(context);
    TextStyle lit(double t) => base.copyWith(
          color: Colors.white.withValues(
            alpha: lerpDouble(PlayerTokens.aTertiary, PlayerTokens.aPrimary, t),
          ),
        );
    final Widget text = Text(
      labels[i],
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final position = this.position;
    if (position == null) {
      return AnimatedDefaultTextStyle(
        duration: PlayerTokens.dFast,
        style: lit(i == selected ? 1 : 0),
        child: text,
      );
    }
    return ValueListenableBuilder<double>(
      valueListenable: position,
      child: text,
      builder: (context, at, child) => DefaultTextStyle(
        style: lit((1 - (at - i).abs()).clamp(0.0, 1.0)),
        child: child!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < labels.length; i++)
          Flexible(
            child: Semantics(
              button: true,
              selected: i == selected,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (i == selected) return;
                  MotionHaptics.selection();
                  onSelected(i);
                },
                child: Padding(
                  padding: const EdgeInsets.only(
                    right: PlayerTokens.s4,
                    top: PlayerTokens.s2,
                    bottom: PlayerTokens.s2,
                  ),
                  child: _label(context, i),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
