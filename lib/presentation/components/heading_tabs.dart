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

  const HeadingTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.style,
  });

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
                  child: AnimatedDefaultTextStyle(
                    duration: PlayerTokens.dFast,
                    style: (style ?? PlayerTokens.paneTitle(context)).copyWith(
                      color: Colors.white.withValues(
                        alpha: i == selected
                            ? PlayerTokens.aPrimary
                            : PlayerTokens.aTertiary,
                      ),
                    ),
                    child: Text(
                      labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
