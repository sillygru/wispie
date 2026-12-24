import 'dart:math' as math;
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

  /// Behind the row. Without [showsFill] it only appears while pulled.
  final Color fill;
  final bool showsFill;

  /// Uncovered by pulling the row to the right. Without one the row stays put
  /// that way.
  final SwipeBandAction? startAction;

  /// Uncovered by pulling the row to the left.
  final SwipeBandAction? endAction;
  final bool enabled;

  const SwipeBand({
    super.key,
    required this.child,
    required this.fill,
    this.showsFill = true,
    this.startAction,
    this.endAction,
    this.enabled = true,
  });

  @override
  State<SwipeBand> createState() => _SwipeBandState();
}

class _SwipeBandState extends State<SwipeBand>
    with SingleTickerProviderStateMixin {
  static const double _commit = 84;

  /// How much further the row gives once it is past the commit point.
  static const double _give = 44;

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

  Widget _action(SwipeBandAction action, {required bool atStart}) {
    final double shown = _shift.value.abs();
    // Rides in with the row until there is room for all of it.
    final double inset = math.min(0, shown - _commit);
    return Positioned(
      top: 0,
      bottom: 0,
      left: atStart ? inset : null,
      right: atStart ? null : inset,
      width: math.max(shown, _commit),
      child: Opacity(
        opacity:
            ((shown - AppTokens.s5) / (_commit - AppTokens.s5)).clamp(0.0, 1.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppIcon(
              action.icon,
              size: AppTokens.iconMd,
              color: action.foreground,
            ),
            const SizedBox(height: AppTokens.s1),
            Text(
              action.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTokens.meta(context).copyWith(
                color: action.foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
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
      child: CustomPaint(
        painter: _BandPainter(
          shift: _shift,
          commit: _commit,
          fill: widget.fill,
          showsFill: widget.showsFill,
          start: start?.color ?? widget.fill,
          end: end?.color ?? widget.fill,
        ),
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
      ),
    );
  }
}

/// Square at rest; the trailing corners round off as the row is pulled away.
class _BandPainter extends CustomPainter {
  final ValueNotifier<double> shift;
  final double commit;
  final Color fill;
  final bool showsFill;
  final Color start;
  final Color end;

  _BandPainter({
    required this.shift,
    required this.commit,
    required this.fill,
    required this.showsFill,
    required this.start,
    required this.end,
  }) : super(repaint: shift);

  @override
  void paint(Canvas canvas, Size size) {
    final double dx = shift.value;
    if (dx == 0) {
      if (showsFill) canvas.drawRect(Offset.zero & size, Paint()..color = fill);
      return;
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final double pulled = dx.abs();
    final double r = math.min(pulled, AppTokens.rMd);
    final Radius radius = Radius.circular(r);
    final double w = size.width;
    final double h = size.height;

    // Drawn for a pull to the right, mirrored for the other side.
    if (dx < 0) {
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }
    final double along = (pulled / commit).clamp(0.0, 1.0);
    final Color action = dx > 0 ? start : end;
    canvas.drawPath(
      Path()
        ..lineTo(pulled + r, 0)
        ..arcToPoint(Offset(pulled, r), radius: radius, clockwise: false)
        ..lineTo(pulled, h - r)
        ..arcToPoint(Offset(pulled + r, h), radius: radius, clockwise: false)
        ..lineTo(0, h)
        ..close(),
      Paint()
        ..color = action.withValues(alpha: along == 1 ? 1 : 0.3 + 0.4 * along),
    );
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTRB(pulled, 0, w + pulled, h),
        topLeft: radius,
        bottomLeft: radius,
      ),
      Paint()
        ..color = showsFill
            ? fill
            : fill.withValues(alpha: fill.a * r / AppTokens.rMd),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BandPainter old) =>
      old.fill != fill ||
      old.showsFill != showsFill ||
      old.start != start ||
      old.end != end;
}
