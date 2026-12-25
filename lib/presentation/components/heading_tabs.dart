import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../motion/motion.dart';
import '../tokens/player_tokens.dart';

/// Two or three views of one page as pills. The open one is cream, the rest are
/// plain grey text beside it.
class HeadingTabs extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Where the pages below are, when they can be swiped. The pill then fades
  /// over with the finger instead of after it.
  final ValueListenable<double>? position;

  const HeadingTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.position,
  });

  Widget _pill(BuildContext context, String label, double lit) => Container(
        padding: const EdgeInsets.symmetric(
          horizontal: PlayerTokens.s4 - 1,
          vertical: PlayerTokens.s2 + 2,
        ),
        decoration: BoxDecoration(
          color: PlayerTokens.cream.withValues(alpha: lit),
          borderRadius: PlayerTokens.brPill,
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PlayerTokens.trackTitle(context).copyWith(
            fontSize: 15.5,
            height: 1.2,
            color: Color.lerp(
              PlayerTokens.creamSecondary,
              PlayerTokens.black,
              lit,
            ),
          ),
        ),
      );

  Widget _tab(BuildContext context, int i) {
    final position = this.position;
    if (position == null) {
      return TweenAnimationBuilder<double>(
        tween: Tween(end: i == selected ? 1 : 0),
        duration: PlayerTokens.dFast,
        builder: (context, lit, _) => _pill(context, labels[i], lit),
      );
    }
    return ValueListenableBuilder<double>(
      valueListenable: position,
      builder: (context, at, _) =>
          _pill(context, labels[i], (1 - (at - i).abs()).clamp(0.0, 1.0)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: PlayerTokens.s1),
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
                child: _tab(context, i),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
