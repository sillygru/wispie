import 'package:flutter/material.dart';

import '../tokens/app_icons.dart';
import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';
import 'app_icon.dart';
import 'pressable.dart';

/// Icon over a label on a tonal block, for the few main actions of a sheet.
class AppActionTile extends StatelessWidget {
  final AppIconData icon;
  final String label;

  /// Null greys the tile out.
  final VoidCallback? onTap;

  /// Switched on: the tile fills with the ink colour.
  final bool active;

  /// Replaces the ink on the icon where the colour carries meaning.
  final Color? iconColor;

  const AppActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.iconColor,
  });

  static const double height = 72;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Color foreground = active ? palette.onInk : palette.ink;
    return Semantics(
      button: true,
      enabled: onTap != null,
      toggled: active,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? AppTokens.aTertiary : 1,
          child: AnimatedContainer(
            duration: AppTokens.dFast,
            curve: AppTokens.cStandard,
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s1),
            decoration: BoxDecoration(
              color: active ? palette.ink : AppTokens.surface(1),
              borderRadius: AppTokens.brMd,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppIcon(
                  icon,
                  size: AppTokens.iconMd,
                  color: active ? foreground : iconColor ?? foreground,
                ),
                const SizedBox(height: AppTokens.s2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.2),
                  style: AppTokens.cardTitle(context)
                      .copyWith(fontSize: 13, color: foreground),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
