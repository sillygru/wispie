import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';
import 'press_highlight.dart';

/// The one raised surface in the app.
///
/// A [raised] surface is one flat step lighter than the page, a [well] one is
/// darker. No borders and no shadows, and never a surface inside a surface.
class AppSurface extends StatelessWidget {
  final Widget child;

  /// 1 = resting, 2 = selected / pressed / emphasised.
  final int level;

  /// Which layer this surface lives on — drives both fill and shadow. Defaults
  /// to [AppDepth.raised]: a card that lifts. Pass [AppDepth.well] for a sunk,
  /// recessed field, or [AppDepth.floating] for chrome that hovers over content.
  final AppDepth depth;

  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final BorderRadius? borderRadius;

  /// Washes the fill toward the accent — used for the active item, replacing
  /// what would otherwise be an outline.
  final Color? accentTint;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Renders no fill at all. For grouping and padding without a visible box.
  final bool transparent;

  /// Clips the child to the surface's corners — needed when the child is an
  /// image or another widget that would otherwise paint past them.
  final bool clipContent;

  const AppSurface({
    super.key,
    required this.child,
    this.level = 1,
    this.depth = AppDepth.raised,
    this.padding = const EdgeInsets.all(AppTokens.s4),
    this.margin,
    this.borderRadius,
    this.accentTint,
    this.onTap,
    this.onLongPress,
    this.transparent = false,
    this.clipContent = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.circular(AppTokens.rPanel);
    final canvas = Theme.of(context).scaffoldBackgroundColor;

    // Baked against the canvas rather than left translucent, so each block is
    // one flat colour the way the setup flow's cards are.
    Color fill = transparent
        ? Colors.transparent
        : depth == AppDepth.well
            ? Color.alphaBlend(AppTokens.wellFill, canvas)
            : Color.alphaBlend(
                AppTokens.fgPrimary.withValues(
                  alpha: level >= 2
                      ? AppTokens.surface2Alpha
                      : AppTokens.surface1Alpha,
                ),
                canvas,
              );
    if (accentTint != null && !transparent) {
      fill = Color.alphaBlend(
        accentTint!.withValues(alpha: AppTokens.accentWashAlpha),
        fill,
      );
    }

    Widget content = Container(
      padding: padding,
      clipBehavior: clipContent ? Clip.antiAlias : Clip.none,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
      ),
      // Ink canvas for ListTile splashes. Unclipped on purpose: it sits inside
      // the padding, so a radius here would cut the content's own corners.
      child: Material(
        type: MaterialType.transparency,
        child: child,
      ),
    );

    if (onTap != null || onLongPress != null) {
      content = PressHighlight(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: radius,
        child: content,
      );
    }

    if (margin != null) {
      content = Padding(padding: margin!, child: content);
    }

    return content;
  }
}

/// A vertical stack of rows straight on the page, without a box around it.
class AppSurfaceGroup extends StatelessWidget {
  final List<Widget> children;
  final EdgeInsetsGeometry? margin;

  const AppSurfaceGroup({
    super.key,
    required this.children,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}
