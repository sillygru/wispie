import 'package:flutter/material.dart';

import '../motion/motion_tokens.dart';
import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';
import 'press_highlight.dart';
import '../tokens/app_icons.dart';
import 'app_icon.dart';
import '../utils/wide_layout.dart';

/// Opens the app's one bottom sheet.
///
/// Every `showModalBottomSheet` in the app routes through here so the grab
/// handle, corner radius, fill and safe-area handling are decided once.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
  bool isScrollControlled = true,
  bool showHandle = true,
  bool toBottomEdge = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    // Over the dock, which a tab's own navigator sits under.
    useRootNavigator: true,
    isScrollControlled: isScrollControlled,
    backgroundColor: Colors.transparent,
    barrierColor: AppTokens.black.withValues(alpha: AppTokens.sheetScrimAlpha),
    sheetAnimationStyle: const AnimationStyle(
      duration: MotionTokens.medium,
      reverseDuration: MotionTokens.exit,
    ),
    builder: (sheetContext) {
      final sheet = AppSheet(
        title: title,
        showHandle: showHandle,
        toBottomEdge: toBottomEdge,
        child: Builder(builder: builder),
      );
      // A panel that floats clear of the screen's edges, like the bottom bar.
      final EdgeInsets media = MediaQuery.viewPaddingOf(sheetContext);
      if (!WideLayout.isWide(sheetContext)) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            AppTokens.s2 + 2,
            0,
            AppTokens.s2 + 2,
            media.bottom > 0 ? media.bottom : AppTokens.s3,
          ),
          child: MediaQuery.removePadding(
            context: sheetContext,
            removeBottom: true,
            child: sheet,
          ),
        );
      }
      // Capped on wide windows so sheets read as centered dialogs rather
      // than full-width phone sheets stretched across a desktop window.
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.s5),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: WideLayout.maxSheetWidth,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppTokens.rSheet),
                child: sheet,
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The sheet shell: grab handle, optional title, flat fill, round corners.
class AppSheet extends StatelessWidget {
  final Widget child;
  final String? title;
  final bool showHandle;

  /// For a sheet whose list runs under the system bar. The list then keeps its
  /// own end clear of it.
  final bool toBottomEdge;

  /// Trailing action in the title row — a "Done", a clear button.
  final Widget? action;

  const AppSheet({
    super.key,
    required this.child,
    this.title,
    this.showHandle = true,
    this.toBottomEdge = false,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final sheetRadius = BorderRadius.circular(AppTokens.rSheet);

    return Container(
      decoration: BoxDecoration(
        color: context.palette.sheet,
        borderRadius: sheetRadius,
      ),
      // Ink canvas for ListTile descendants: without an intervening Material
      // their splashes paint on this DecoratedBox and trip the
      // "ink splashes may be invisible" assertion in debug.
      child: Material(
        type: MaterialType.transparency,
        borderRadius: sheetRadius,
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          bottom: !toBottomEdge,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showHandle)
                Padding(
                  padding: const EdgeInsets.only(
                    top: AppTokens.s3,
                    bottom: AppTokens.s2,
                  ),
                  child: Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppTokens.fg(0.2),
                        borderRadius: AppTokens.brPill,
                      ),
                    ),
                  ),
                ),
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.s5,
                    AppTokens.s2,
                    AppTokens.s3,
                    AppTokens.s3,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTokens.paneTitle(context),
                        ),
                      ),
                      if (action != null) action!,
                    ],
                  ),
                ),
              Flexible(child: child),
              if (!toBottomEdge) const SizedBox(height: AppTokens.s2),
            ],
          ),
        ),
      ),
    );
  }
}

/// A single tappable action inside a sheet. Replaces the `ListTile`s that
/// option sheets currently hand-build, each with its own icon tint.
class AppSheetAction extends StatelessWidget {
  final AppIconData? icon;
  final String label;
  final String? description;
  final VoidCallback? onTap;

  /// Destructive actions — delete, remove, reset.
  final bool isDanger;

  /// Trailing slot for a switch or a check mark.
  final Widget? trailing;

  const AppSheetAction({
    super.key,
    this.icon,
    required this.label,
    this.description,
    this.onTap,
    this.isDanger = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final color = isDanger ? AppTokens.danger : AppTokens.fgPrimary;

    return PressHighlight(
      onTap: onTap,
      borderRadius: BorderRadius.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.s5,
          vertical: AppTokens.s3 + 2,
        ),
        child: Row(
          children: [
            if (icon case final icon?) ...[
              AppIcon(icon, size: 22, color: color),
              const SizedBox(width: AppTokens.s4),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: AppTokens.rowTitle(context).copyWith(
                      color: color,
                    ),
                  ),
                  if (description != null) ...[
                    const SizedBox(height: 2),
                    Text(description!, style: AppTokens.meta(context)),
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
      ),
    );
  }
}
