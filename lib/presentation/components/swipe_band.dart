import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import '../../domain/services/panel_release.dart';
import '../../services/display_refresh_service.dart';
import '../motion/motion.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import 'app_icon.dart';

class SwipeBandAction {
  final AppIconData icon;
  final String label;
  final Color color;

  /// Reads on top of [color].
  final Color foreground;
  final VoidCallback onCommit;

  const SwipeBandAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.foreground,
    required this.onCommit,
  });
}

/// A full-width list row that can be pulled aside for one action per side, and
/// springs back afterwards. For rows that leave the list, use `SwipeActionRow`.
class SwipeBand extends StatefulWidget {
  final Widget child;

  /// Uncovered by pulling the row to the right. Without one the row stays put
  /// that way.
  final SwipeBandAction? startAction;

  /// Uncovered by pulling the row to the left.
  final SwipeBandAction? endAction;
  final bool enabled;

  const SwipeBand({
    super.key,
    required this.child,
    this.startAction,
    this.endAction,
    this.enabled = true,
  });

  @override
  State<SwipeBand> createState() => _SwipeBandState();
}

class _SwipeBandState extends State<SwipeBand>
    with SingleTickerProviderStateMixin {
  static const double _commit = 104;

  /// How much further the row gives once it is past the commit point.
  static const double _give = 52;

  static const double _margin = AppTokens.s2;
  static const double _inset = 3;

  static const double _flingVelocity = 900;
  static const double _flingDistance = 32;

  static const Set<PointerDeviceKind> _devices = {
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
  };

  final ValueNotifier<double> _shift = ValueNotifier<double>(0);

  // Made on the first pull: a list holds many rows and few are ever swiped.
  AnimationController? _settling;
  double _raw = 0;
  bool _reached = false;
  bool _dragging = false;

  @override
  void didUpdateWidget(SwipeBand oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The recognizer goes away mid-pull and never reports the release.
    if (!widget.enabled && _dragging) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _release(commit: false);
      });
    }
  }

  @override
  void dispose() {
    _settling?.dispose();
    _shift.dispose();
    super.dispose();
  }

  void _onStart(DragStartDetails _) {
    _settling?.stop();
    _dragging = true;
    _reached = false;
    _raw = PanelRelease.unresist(
      _shift.value,
      low: -_commit,
      high: _commit,
      room: _give,
    );
  }

  void _onUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    DisplayRefreshService.instance.boost120();
    _raw = (_raw + (details.primaryDelta ?? 0)).clamp(
      widget.endAction == null ? 0 : double.negativeInfinity,
      widget.startAction == null ? 0 : double.infinity,
    );
    _shift.value = PanelRelease.resist(
      _raw,
      low: -_commit,
      high: _commit,
      room: _give,
    );
    final bool reached = _raw.abs() >= _commit;
    if (reached == _reached) return;
    _reached = reached;
    reached ? MotionHaptics.medium() : MotionHaptics.selection();
  }

  void _onEnd(DragEndDetails details) {
    if (!_dragging) return;
    final double velocity = details.primaryVelocity ?? 0;
    final bool flung = velocity.abs() > _flingVelocity &&
        velocity.sign == _raw.sign &&
        _raw.abs() > _flingDistance;
    // Flicked back towards rest: a change of mind, however far it got.
    final bool recalled =
        velocity.abs() > _flingVelocity && velocity.sign != _raw.sign;
    _release(commit: flung || (_reached && !recalled));
  }

  void _release({required bool commit}) {
    if (!_dragging) return;
    _dragging = false;
    final SwipeBandAction? action =
        _raw > 0 ? widget.startAction : widget.endAction;
    // Before settling, so a cover that flies off leaves from under the finger.
    if (commit) action?.onCommit();
    if (!mounted) return;
    if (MotionPolicy.read(context).reduceMotion) {
      _shift.value = 0;
      return;
    }
    final AnimationController settling =
        _settling ??= AnimationController.unbounded(vsync: this)
          ..addListener(() => _shift.value = _settling!.value);
    settling.value = _shift.value;
    MotionSprings.driveTo(
      settling,
      0,
      spring: MotionSprings.stage,
      tolerance: const Tolerance(distance: 0.3, velocity: 8),
      velocity: 0,
      onDone: () {
        if (mounted && !_dragging) _shift.value = 0;
      },
    );
  }

  /// The slab left behind by the row, as wide as the row was pulled.
  Widget _action(SwipeBandAction action, {required bool atStart}) {
    final double shown = _shift.value.abs();
    final double width = shown - _margin * 2;
    if (width <= 0) return const SizedBox.shrink();
    final bool ready = shown >= _commit;
    return Positioned(
      top: _inset,
      bottom: _inset,
      left: atStart ? _margin : null,
      right: atStart ? null : _margin,
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: action.color.withValues(
            alpha: ready ? 1 : 0.35 + 0.4 * shown / _commit,
          ),
          borderRadius: AppTokens.brMd,
        ),
        child: ClipRRect(
          borderRadius: AppTokens.brMd,
          child: OverflowBox(
            maxWidth: _commit + _give,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppIcon(
                  action.icon,
                  size: AppTokens.iconMd,
                  color: action.foreground,
                ),
                AnimatedSize(
                  duration: AppTokens.dFast,
                  curve: AppTokens.cStandard,
                  child: width < _commit - _margin * 2
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(left: AppTokens.s2),
                          child: Text(
                            action.label,
                            maxLines: 1,
                            softWrap: false,
                            style: AppTokens.rowSubtitle(context).copyWith(
                              color: action.foreground,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final SwipeBandAction? start = widget.startAction;
    final SwipeBandAction? end = widget.endAction;
    final bool enabled = widget.enabled && (start != null || end != null);
    return GestureDetector(
      supportedDevices: _devices,
      onHorizontalDragStart: enabled ? _onStart : null,
      onHorizontalDragUpdate: enabled ? _onUpdate : null,
      onHorizontalDragEnd: enabled ? _onEnd : null,
      onHorizontalDragCancel: enabled ? () => _release(commit: false) : null,
      child: ValueListenableBuilder<double>(
        valueListenable: _shift,
        child: widget.child,
        builder: (context, shift, child) => ClipRect(
          clipBehavior: shift == 0 ? Clip.none : Clip.hardEdge,
          child: Stack(
            children: [
              Transform.translate(offset: Offset(shift, 0), child: child),
              if (shift > 0 && start != null) _action(start, atStart: true),
              if (shift < 0 && end != null) _action(end, atStart: false),
            ],
          ),
        ),
      ),
    );
  }
}
