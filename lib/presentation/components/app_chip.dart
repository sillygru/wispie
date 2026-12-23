import 'package:flutter/material.dart';

import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';
import 'pressable.dart';
import '../tokens/app_icons.dart';
import 'app_icon.dart';

/// A selectable pill — filter chips, choice chips, tag toggles.
///
/// The selected chip is a solid off-white block, so the choice reads at a
/// glance on any cover colour. The others are quiet tonal fills.
class AppChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Leading glyph, e.g. a filter icon.
  final AppIconData? icon;

  const AppChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final fg = selected ? palette.onInk : AppTokens.fgPrimary;

    return Semantics(
        button: true,
        selected: selected,
        child: Pressable(
          onTap: onTap,
          haptic: PressHaptic.selection,
          child: AnimatedContainer(
            duration: AppTokens.dFast,
            curve: AppTokens.cStandard,
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.s4,
              vertical: AppTokens.s2 + 2,
            ),
            decoration: BoxDecoration(
              color: selected ? palette.ink : AppTokens.surface(2),
              borderRadius: AppTokens.brPill,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  AppIcon(icon!, size: 16, color: fg),
                  const SizedBox(width: AppTokens.s1),
                ],
                Text(
                  label,
                  style: AppTokens.rowTitle(context)
                      .copyWith(fontSize: 14.5, height: 1.2, color: fg),
                ),
              ],
            ),
          ),
        ));
  }
}
