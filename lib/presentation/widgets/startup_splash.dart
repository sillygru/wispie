import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../services/startup_gate.dart';
import '../motion/motion_policy.dart';
import '../tokens/app_tokens.dart';

/// The opening screen, over [child] until [StartupGate] opens.
///
/// Repeats the native launch layout, so the hand-over on iOS and Android 11
/// and older does not move anything.
class StartupSplash extends StatefulWidget {
  const StartupSplash({super.key, required this.child});

  final Widget child;

  @override
  State<StartupSplash> createState() => _StartupSplashState();
}

class _StartupSplashState extends State<StartupSplash> {
  late bool _present = StartupGate.covered.value;

  /// After the frame: a zero-length fade ends while the tree is building.
  void _remove() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _present = false);
      });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_present)
          ValueListenableBuilder<bool>(
            valueListenable: StartupGate.covered,
            builder: (context, covered, art) => IgnorePointer(
              ignoring: !covered,
              child: AnimatedOpacity(
                opacity: covered ? 1 : 0,
                duration: MotionPolicy.of(context).duration(AppTokens.dBase),
                curve: AppTokens.cStandard,
                onEnd: _remove,
                child: art,
              ),
            ),
            child: const AbsorbPointer(
              child: ExcludeSemantics(child: _SplashArt()),
            ),
          ),
      ],
    );
  }
}

class _SplashArt extends StatelessWidget {
  const _SplashArt();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppTokens.splashBackground,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Landscape phones and small windows are too short for both parts.
          final scale = math.min(
            1.0,
            constraints.maxHeight / AppTokens.splashMinHeight,
          );
          return Stack(
            alignment: Alignment.bottomCenter,
            children: [
              _part(StartupGate.splashGhost, AppTokens.splashGhostSize * scale),
              Positioned(
                bottom: AppTokens.splashWordBottom * scale,
                child: _part(
                  StartupGate.splashWord,
                  AppTokens.splashWordSize * scale,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Overflows a narrow screen evenly on both sides instead of shrinking.
  Widget _part(ImageProvider image, Size size) => OverflowBox(
        fit: OverflowBoxFit.deferToChild,
        maxWidth: size.width,
        maxHeight: size.height,
        alignment: Alignment.bottomCenter,
        child: Image(
          image: image,
          width: size.width,
          height: size.height,
          filterQuality: FilterQuality.medium,
        ),
      );
}
