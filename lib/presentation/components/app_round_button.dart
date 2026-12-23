import 'package:flutter/material.dart';

import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';
import 'app_icon.dart';
import 'pressable.dart';
import '../tokens/app_icons.dart';

/// The one circular control. [solid] is the page's main action in off-white;
/// otherwise it is a quiet tonal circle beside it.
class AppRoundButton extends StatelessWidget {
  final AppIconData? icon;

  /// Replaces [icon] when the glyph animates. Receives the foreground colour.
  final Widget Function(Color foreground)? glyphBuilder;

  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final bool solid;

  const AppRoundButton({
    super.key,
    required this.tooltip,
    required this.onTap,
    this.icon,
    this.glyphBuilder,
    this.size = 48,
    this.solid = false,
  }) : assert(icon != null || glyphBuilder != null);

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Color foreground = solid ? palette.onInk : palette.ink;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: Pressable(
          onTap: onTap,
          child: Opacity(
            opacity: onTap == null ? AppTokens.aTertiary : 1,
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: solid ? palette.ink : AppTokens.surface(2),
              ),
              child: glyphBuilder?.call(foreground) ??
                  AppIcon(
                    icon!,
                    size: size * 0.45,
                    color: foreground,
                    strokeWidth: AppTokens.iconStrokeEmphasis,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}
