import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/startup_gate.dart';
import '../motion/motion_policy.dart';
import '../tokens/app_tokens.dart';

/// The opening screen, over [child] until [StartupGate] opens.
///
/// Starts from the frame the native splash ends on: a small ghost in the middle.
/// It blinks while Home loads, then ducks away and Home opens from that spot.
class StartupSplash extends StatefulWidget {
  const StartupSplash({super.key, required this.child});

  final Widget child;

  @override
  State<StartupSplash> createState() => _StartupSplashState();
}

class _StartupSplashState extends State<StartupSplash>
    with TickerProviderStateMixin {
  late final AnimationController _idle;
  late final AnimationController _exit;
  final bool _shown = StartupGate.covered.value;
  late bool _present = _shown;

  @override
  void initState() {
    super.initState();
    _idle = AnimationController(vsync: this, duration: AppTokens.dSplashIdle);
    _exit = AnimationController(vsync: this, duration: AppTokens.dSplashExit);
    if (_shown) StartupGate.covered.addListener(_leave);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_present) return;
    if (!MotionPolicy.of(context).animates) {
      _idle.reset();
    } else if (!_idle.isAnimating) {
      unawaited(_idle.repeat());
    }
  }

  @override
  void dispose() {
    StartupGate.covered.removeListener(_leave);
    _idle.dispose();
    _exit.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (StartupGate.covered.value || !_present) return;
    if (MotionPolicy.read(context).animates) {
      await _exit.forward().orCancel.catchError((_) {});
    }
    if (!mounted) return;
    _idle.stop();
    setState(() => _present = false);
  }

  @override
  Widget build(BuildContext context) {
    // The tree above [child] never changes shape, so Home keeps its state.
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: widget.child),
        if (_present)
          ValueListenableBuilder<bool>(
            valueListenable: StartupGate.covered,
            builder: (context, covered, splash) =>
                IgnorePointer(ignoring: !covered, child: splash),
            child: AbsorbPointer(
              child: ExcludeSemantics(
                child: ClipPath(
                  clipper: _HomeHole(_exit),
                  child: ColoredBox(
                    color: AppTokens.splashBackground,
                    child: Center(child: _Ghost(idle: _idle, exit: _exit)),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Everything except a circle that grows from the middle to past the corners.
class _HomeHole extends CustomClipper<Path> {
  _HomeHole(this.exit) : super(reclip: exit);

  static const Curve _open = Interval(0.4, 1, curve: Curves.easeInOut);

  final Animation<double> exit;

  @override
  Path getClip(Size size) {
    final bounds = Offset.zero & size;
    final radius = _open.transform(exit.value) *
        size.bottomRight(Offset.zero).distance /
        2;
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds)
      ..addOval(Rect.fromCircle(center: bounds.center, radius: radius));
  }

  @override
  bool shouldReclip(_HomeHole oldClipper) => oldClipper.exit != exit;
}

class _Ghost extends StatelessWidget {
  const _Ghost({required this.idle, required this.exit});

  static const Curve _blink = Interval(0.2, 0.37);
  static const Curve _rise = Interval(0, 0.19, curve: Curves.easeOut);
  static const Curve _drop = Interval(0.19, 0.45, curve: Curves.easeInCubic);

  /// How far the lids close, and where the eyes sit on the canvas.
  static const double _lidTravel = 0.92;
  static const Alignment _eyeLine = Alignment(0, 0.104);

  final Animation<double> idle;
  final Animation<double> exit;

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: SizedBox.square(
        dimension: AppTokens.splashWindow,
        child: OverflowBox(
          maxWidth: AppTokens.splashCanvas,
          maxHeight: AppTokens.splashCanvas,
          child: AnimatedBuilder(
            animation: Listenable.merge([idle, exit]),
            builder: (context, _) {
              final lid = 1 -
                  _lidTravel * math.sin(math.pi * _blink.transform(idle.value));
              final dy = AppTokens.splashDrop * _drop.transform(exit.value) -
                  AppTokens.splashRise * _rise.transform(exit.value);
              return Transform.translate(
                offset: Offset(0, dy),
                child: Stack(
                  children: [
                    const _Part(StartupGate.splashBody),
                    Transform.scale(
                      scaleY: lid,
                      alignment: _eyeLine,
                      child: const _Part(StartupGate.splashEyes),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Part extends StatelessWidget {
  const _Part(this.image);

  final ImageProvider image;

  @override
  Widget build(BuildContext context) => Image(
        image: image,
        width: AppTokens.splashCanvas,
        height: AppTokens.splashCanvas,
        filterQuality: FilterQuality.medium,
      );
}
