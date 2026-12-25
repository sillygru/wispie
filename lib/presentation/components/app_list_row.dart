import 'package:flutter/material.dart';

import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';
import 'press_highlight.dart';
import '../tokens/app_icons.dart';
import 'app_icon.dart';

/// The one list row in the app — the counterpart to the player's
/// [PlayerTrackRow], with the same anatomy so a song in a library list and a
/// song in the queue read as the same object.
///
/// The playing row and a selected one sit on a rounded panel; the text stays
/// the same.
class AppListRow extends StatelessWidget {
  /// Artwork or icon. Sized by the caller; [AppRowIcon] and
  /// [AppRowArt] cover the common cases.
  final Widget? leading;

  final String title;

  /// Second line. A plain string covers most cases; pass [subtitleWidget] when
  /// it needs to be a duration display or a live-updating widget.
  final String? subtitle;
  final Widget? subtitleWidget;

  /// Right-hand slot: a chevron, an icon button, a switch, a drag handle.
  final Widget? trailing;

  /// Currently playing.
  final bool isActive;

  /// Part of a multi-selection: the whole row gets a tonal fill.
  final bool isSelected;

  /// De-emphasised — suggest-less tracks, already-played rows.
  final bool isDimmed;

  /// Struck through, for excluded items.
  final bool strikeThrough;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Optional custom title widget (e.g. FittedBox for sidebars).
  final Widget? titleWidget;

  /// Max lines for title. Null allows unlimited lines (wrapping).
  final int? titleMaxLines;

  /// Max lines for subtitle. Null allows unlimited lines (wrapping).
  final int? subtitleMaxLines;

  /// Tighter vertical rhythm, for dense settings lists.
  final bool dense;

  /// Roomier rhythm for song rows that carry a third (meta) line.
  final bool tall;

  /// A song in a list: the row runs out past the page margin, so that its
  /// panel is wider than its content.
  final bool banded;

  /// Extra room at the end of a [banded] row, for a rail drawn over the list.
  final double endInset;

  const AppListRow({
    super.key,
    this.leading,
    required this.title,
    this.titleWidget,
    this.subtitle,
    this.subtitleWidget,
    this.trailing,
    this.isActive = false,
    this.isSelected = false,
    this.isDimmed = false,
    this.strikeThrough = false,
    this.onTap,
    this.onLongPress,
    this.dense = false,
    this.tall = false,
    this.banded = false,
    this.endInset = 0,
    this.titleMaxLines,
    this.subtitleMaxLines,
  });

  /// Page margin left outside a [banded] row, and its own padding inside.
  static const double bandMargin = AppTokens.s2;
  static const double bandPadding = AppTokens.gutter - bandMargin;

  @override
  Widget build(BuildContext context) {
    final hasSubtitle = subtitle != null || subtitleWidget != null;

    final titleColor =
        AppTokens.fg(isDimmed ? AppTokens.aTertiary : AppTokens.aPrimary);

    final row = Container(
      decoration: isSelected || isActive
          ? BoxDecoration(
              color: AppTokens.surface(isSelected ? 2 : 1),
              borderRadius: AppTokens.brMd,
            )
          : null,
      constraints: BoxConstraints(
        minHeight:
            dense ? 60 : (tall ? AppTokens.rowHeightTall : AppTokens.rowHeight),
      ),
      padding: banded
          ? EdgeInsetsDirectional.fromSTEB(
              bandPadding,
              AppTokens.s1 + 2,
              AppTokens.s1 + endInset,
              AppTokens.s1 + 2,
            )
          : EdgeInsets.symmetric(
              horizontal: AppTokens.s3,
              vertical: dense
                  ? AppTokens.s2
                  : (tall ? AppTokens.s3 : AppTokens.s2 + 2),
            ),
      child: Row(
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: AppTokens.s3),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleWidget ??
                    Text(
                      title,
                      maxLines: titleMaxLines,
                      overflow:
                          titleMaxLines == null ? null : TextOverflow.ellipsis,
                      style: AppTokens.rowTitle(context).copyWith(
                        color: titleColor,
                        decoration:
                            strikeThrough ? TextDecoration.lineThrough : null,
                        decorationColor: titleColor,
                      ),
                    ),
                if (hasSubtitle) ...[
                  const SizedBox(height: 2),
                  DefaultTextStyle(
                    style: AppTokens.rowSubtitle(context).copyWith(
                      color: AppTokens.fg(
                        isDimmed ? AppTokens.aTertiary : AppTokens.aSecondary,
                      ),
                    ),
                    maxLines: subtitleMaxLines,
                    overflow: subtitleMaxLines == null
                        ? TextOverflow.clip
                        : TextOverflow.ellipsis,
                    child: subtitleWidget ?? Text(subtitle!),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppTokens.s2),
            trailing!,
          ],
        ],
      ),
    );

    if (onTap == null && onLongPress == null) return row;

    return PressHighlight(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: AppTokens.brMd,
      child: row,
    );
  }
}

/// Icon for a row's leading slot, on a tile shaped like the ghost: round at the
/// top, flatter at the foot. As tall as a cover, so all rows line up.
class AppRowIcon extends StatelessWidget {
  final AppIconData icon;

  /// Only where the colour carries meaning, such as a heart or a delete.
  final Color? color;

  /// Whether this row is selected or currently in effect.
  final bool active;

  final double size;

  const AppRowIcon({
    super.key,
    required this.icon,
    this.color,
    this.active = false,
    this.size = AppTokens.artSize,
  });

  static const double _foot = 13;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final double width = size - AppTokens.s1;
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Container(
          width: width,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? palette.ink : AppTokens.surface(1),
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(width / 2),
              bottom: Radius.circular(_foot * size / AppTokens.artSize),
            ),
          ),
          child: AppIcon(
            icon,
            color: color ?? (active ? palette.onInk : palette.ink),
            size: size * 0.46,
          ),
        ),
      ),
    );
  }
}

/// Rounded artwork slot at the row's standard size.
class AppRowArt extends StatelessWidget {
  final Widget child;
  final double size;

  const AppRowArt({
    super.key,
    required this.child,
    this.size = AppTokens.artSize,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: AppTokens.brSm,
      child: SizedBox(width: size, height: size, child: child),
    );
  }
}
