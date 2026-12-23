import 'package:flutter/material.dart';

import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import 'app_icon.dart';
import 'pressable.dart';

/// An icon with its label beside it and no box around either. For small rows
/// of page actions, where an icon alone would need explaining.
class AppTextAction extends StatelessWidget {
  final AppIconData icon;
  final String label;
  final VoidCallback? onTap;

  /// Switched on, shown in [accent].
  final bool active;
  final Color? accent;

  const AppTextAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final Color color = active
        ? accent ?? Theme.of(context).colorScheme.primary
        : AppTokens.fgPrimary;
    return Semantics(
      button: true,
      toggled: active,
      child: Pressable(
        onTap: onTap,
        haptic: PressHaptic.selection,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppTokens.s3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(icon, size: AppTokens.iconMd - 2, color: color),
              const SizedBox(width: AppTokens.s2),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.rowTitle(context)
                      .copyWith(fontSize: 14.5, color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
