import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../motion/motion.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import 'app_icon.dart';

/// The block every search and filter box is drawn on.
class _FieldTile extends StatelessWidget {
  final Widget child;
  final double height;

  const _FieldTile({required this.child, required this.height});

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(
          color: AppTokens.wellFill,
          borderRadius: AppTokens.brPill,
        ),
        child: child,
      );
}

/// Text field for searching or filtering, with a clear button once it holds
/// something.
class AppSearchField extends StatelessWidget {
  static const double defaultHeight = 48;

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback? onSubmitted;

  /// Defaults to emptying [controller] and reporting the change.
  final VoidCallback? onClear;
  final double height;

  const AppSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.focusNode,
    this.onSubmitted,
    this.onClear,
    this.height = defaultHeight,
  });

  void _clear() {
    controller.clear();
    onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final bool reduce = MotionPolicy.of(context).reduceMotion;
    final TextStyle style = AppTokens.rowTitle(context);
    return _FieldTile(
      height: height,
      child: Row(
        children: [
          const SizedBox(width: AppTokens.gutter),
          const AppIcon(
            AppIcons.search,
            size: AppTokens.iconMd - 2,
            color: AppTokens.fgSecondary,
          ),
          const SizedBox(width: AppTokens.s3),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              cursorColor: Theme.of(context).colorScheme.primary,
              textInputAction: TextInputAction.search,
              onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
              onChanged: onChanged,
              style: style,
              decoration: InputDecoration(
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: hint,
                hintStyle: style.copyWith(
                  fontWeight: FontWeight.w500,
                  color: AppTokens.fgTertiary,
                ),
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => AnimatedSwitcher(
              duration: reduce ? Duration.zero : AppTokens.dFast,
              child: value.text.isEmpty
                  ? const SizedBox(width: AppTokens.s4)
                  : IconButton(
                      key: const ValueKey('clear'),
                      tooltip: context.l10n.actionClear,
                      icon: const AppIcon(
                        AppIcons.close,
                        size: AppTokens.iconSm,
                        color: AppTokens.fgSecondary,
                      ),
                      onPressed: onClear ?? _clear,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
