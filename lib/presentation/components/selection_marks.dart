import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/selection_provider.dart';
import '../motion/motion.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import 'app_icon.dart';

/// The gesture rules every selectable song row shares, so a library row, a
/// search hit and a table row all select the same way.
abstract final class SongSelection {
  /// Tap while selecting.
  static void toggle(WidgetRef ref, Song song, {List<Song>? scope}) {
    final notifier = ref.read(selectionProvider.notifier);
    notifier.setScope(scope);
    notifier.toggleSelection(song.filename);
    MotionHaptics.selection();
  }

  /// A hold starts a selection. While selecting, it extends the selection from
  /// the last row touched to this one; with nothing to extend it falls back to
  /// [orElse] (usually the song menu).
  static void longPress(
    WidgetRef ref,
    Song song, {
    List<Song>? scope,
    VoidCallback? orElse,
  }) {
    final notifier = ref.read(selectionProvider.notifier);
    if (!ref.read(selectionProvider).isSelectionMode) {
      // The keyboard would cover the bar that is about to rise.
      FocusManager.instance.primaryFocus?.unfocus();
      notifier.enterSelectionMode(song.filename, scope: scope);
      MotionHaptics.medium();
      return;
    }
    notifier.setScope(scope);
    if (scope != null && notifier.selectRangeTo(song.filename, scope)) {
      MotionHaptics.medium();
      return;
    }
    orElse?.call();
  }
}

/// Accent wash and tick drawn over a row's artwork while it is selected.
class SelectionArtOverlay extends StatelessWidget {
  final bool selected;
  final Color accent;
  final BorderRadius? borderRadius;
  final double iconSize;

  const SelectionArtOverlay({
    super.key,
    required this.selected,
    required this.accent,
    this.borderRadius,
    this.iconSize = AppTokens.iconLg,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = MotionPolicy.of(context).reduceMotion;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: selected ? 1 : 0,
        duration: reduce ? Duration.zero : AppTokens.dFast,
        curve: AppTokens.cStandard,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.78),
            borderRadius: borderRadius ?? AppTokens.brSm,
          ),
          child: Center(
            child: AnimatedScale(
              scale: selected ? 1 : 0.4,
              duration: reduce ? Duration.zero : AppTokens.dBase,
              curve: MotionTokens.popCurve,
              child: AppIcon(
                AppIcons.tick,
                color: AppTokens.onAccent(accent),
                size: iconSize,
                strokeWidth: AppTokens.iconStrokeEmphasis,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round check shown in a row's trailing slot while selecting. Filled, not
/// outlined: an empty slot is a quiet disc, a selected one an accent disc.
class SelectionCheck extends StatelessWidget {
  final bool selected;
  final Color accent;
  final double size;

  const SelectionCheck({
    super.key,
    required this.selected,
    required this.accent,
    this.size = 26,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = MotionPolicy.of(context).reduceMotion;
    return AnimatedContainer(
      duration: reduce ? Duration.zero : AppTokens.dFast,
      curve: AppTokens.cStandard,
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? accent : AppTokens.surface(2),
      ),
      alignment: Alignment.center,
      child: AnimatedScale(
        scale: selected ? 1 : 0,
        duration: reduce ? Duration.zero : AppTokens.dBase,
        curve: MotionTokens.popCurve,
        child: AppIcon(
          AppIcons.tick,
          size: size * 0.62,
          color: AppTokens.onAccent(accent),
          strokeWidth: AppTokens.iconStrokeEmphasis,
        ),
      ),
    );
  }
}

/// Swaps a row's normal trailing actions for a [SelectionCheck] while
/// selecting, animating the width change so titles never jump.
class SelectionTrailing extends StatelessWidget {
  final bool selecting;
  final bool selected;
  final Color accent;
  final Widget? child;

  const SelectionTrailing({
    super.key,
    required this.selecting,
    required this.selected,
    required this.accent,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = MotionPolicy.of(context).reduceMotion;
    final duration = reduce ? Duration.zero : AppTokens.dFast;
    final Widget current = selecting
        ? Padding(
            key: const ValueKey('selecting'),
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s2),
            child: SelectionCheck(selected: selected, accent: accent),
          )
        : KeyedSubtree(
            key: const ValueKey('idle'),
            child: child ?? const SizedBox.shrink(),
          );
    return AnimatedSize(
      duration: duration,
      curve: AppTokens.cStandard,
      alignment: Alignment.centerRight,
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: AppTokens.cStandard,
        switchOutCurve: AppTokens.cStandard,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.centerRight,
          children: [...previous, if (current != null) current],
        ),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.6, end: 1).animate(animation),
            child: child,
          ),
        ),
        child: current,
      ),
    );
  }
}
