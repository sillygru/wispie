import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

/// Heading above a section, with an optional count beside it and an optional
/// action at the end.
class AppSectionHeader extends StatelessWidget {
  final String label;

  /// More room around it, for content pages.
  final bool large;

  /// Quiet text right after the heading, such as "12 albums".
  final String? detail;

  final String? actionLabel;
  final VoidCallback? onActionTap;

  /// Replaces the text action, for a play or sort button.
  final Widget? trailing;

  final EdgeInsetsGeometry? padding;

  const AppSectionHeader({
    super.key,
    required this.label,
    this.large = false,
    this.actionLabel,
    this.onActionTap,
    this.detail,
    this.trailing,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final labelStyle = AppTokens.paneTitle(context);

    return Padding(
      padding: padding ??
          EdgeInsets.fromLTRB(
            AppTokens.gutter,
            large ? AppTokens.s5 : AppTokens.s4,
            AppTokens.s2,
            large ? AppTokens.s3 : AppTokens.s2,
          ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text.rich(
                TextSpan(
                  text: label,
                  children: [
                    if (detail != null)
                      TextSpan(
                        text: '  $detail',
                        style: AppTokens.rowSubtitle(context),
                      ),
                  ],
                ),
                style: labelStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          if (trailing != null) trailing!,
          if (actionLabel != null)
            TextButton(
              onPressed: onActionTap,
              style: TextButton.styleFrom(
                foregroundColor: AppTokens.fgSecondary,
                textStyle: AppTokens.meta(context)
                    .copyWith(fontWeight: FontWeight.w700),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.s3,
                  vertical: AppTokens.s1,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}
