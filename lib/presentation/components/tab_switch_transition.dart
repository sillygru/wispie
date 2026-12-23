import 'package:flutter/material.dart';

import '../motion/frozen_pane.dart';
import '../motion/motion.dart';

/// Shell-tab visibility with motion. The old tab is gone at once and the new
/// one settles in from the side it lives on, drawn from a single texture, so
/// only one page is ever on screen. Hidden tabs stay mounted but [Offstage]
/// with their tickers off.
class TabSwitchTransition extends StatefulWidget {
  final bool active;

  /// +1 when the newly selected tab sits to the right of the old one.
  final int direction;
  final Widget child;

  const TabSwitchTransition({
    super.key,
    required this.active,
    required this.direction,
    required this.child,
  });

  @override
  State<TabSwitchTransition> createState() => _TabSwitchTransitionState();
}

class _TabSwitchTransitionState extends State<TabSwitchTransition>
    with SingleTickerProviderStateMixin {
  static const double _travel = 14;

  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: MotionTokens.exit,
    value: 1,
  )..addStatusListener((_) => _moving.value = _entrance.isAnimating);
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _entrance,
    curve: MotionTokens.standardCurve,
  );
  final ValueNotifier<bool> _moving = ValueNotifier(false);

  @override
  void didUpdateWidget(covariant TabSwitchTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (widget.active && !MotionPolicy.read(context).reduceMotion) {
      _entrance.forward(from: 0);
    } else {
      _entrance.value = 1;
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _entrance.dispose();
    _moving.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Offstage(
      offstage: !widget.active,
      child: TickerMode(
        enabled: widget.active,
        // A hidden tab's covers must not join another tab's hero flights.
        child: HeroMode(
          enabled: widget.active,
          child: FadeTransition(
            opacity: _curve,
            child: AnimatedBuilder(
              animation: _curve,
              builder: (context, child) => Transform.translate(
                offset: Offset(
                  (1 - _curve.value) * widget.direction * _travel,
                  0,
                ),
                child: child,
              ),
              child: FrozenPane(
                moving: _moving,
                snapshot: true,
                child: RepaintBoundary(child: widget.child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
