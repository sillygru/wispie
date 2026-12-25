import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/selection_provider.dart';
import '../motion/motion.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_palette.dart';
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

/// Round check shown in a row's trailing slot while selecting. Filled, not
/// outlined: an empty slot is a quiet disc, a selected one an ink disc.
class SelectionCheck extends StatelessWidget {
  final bool selected;

  /// Only some of what this check stands for is selected.
  final bool partial;
  final double size;

  const SelectionCheck({
    super.key,
    required this.selected,
    this.partial = false,
    this.size = 26,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = MotionPolicy.of(context).reduceMotion;
    final palette = context.palette;
    return AnimatedContainer(
      duration: reduce ? Duration.zero : AppTokens.dFast,
      curve: AppTokens.cStandard,
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.32),
        color: selected || partial ? palette.ink : AppTokens.surface(2),
      ),
      alignment: Alignment.center,
      child: AnimatedScale(
        scale: selected || partial ? 1 : 0,
        duration: reduce ? Duration.zero : AppTokens.dBase,
        curve: MotionTokens.popCurve,
        child: AppIcon(
          partial ? AppIcons.minus : AppIcons.tick,
          size: size * 0.62,
          color: palette.onInk,
          strokeWidth: AppTokens.iconStrokeEmphasis,
        ),
      ),
    );
  }
}

/// Swaps a row's normal trailing actions for a [SelectionCheck] while
/// selecting. Every list row carries one, so it holds no animation of its own.
class SelectionTrailing extends StatelessWidget {
  final bool selecting;
  final bool selected;
  final Widget? child;

  const SelectionTrailing({
    super.key,
    required this.selecting,
    required this.selected,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!selecting) return child ?? const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.s2),
      child: SelectionCheck(selected: selected),
    );
  }
}
