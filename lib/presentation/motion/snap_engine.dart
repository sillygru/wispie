import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

import 'motion_springs.dart';
import 'motion_tokens.dart';

/// Committed moves with generation tokens: a snap overtaken by a newer one never
/// runs its completion. Side effects belong in the start callback.
class SnapEngine {
  SnapEngine(this.controller);

  final AnimationController controller;
  int _generation = 0;

  Future<void> snapTo(
    double target, {
    Duration duration = MotionTokens.medium,
    Curve curve = MotionTokens.standardCurve,
    VoidCallback? onStart,
    VoidCallback? onSettled,
  }) async {
    final generation = ++_generation;
    onStart?.call();
    if (duration <= Duration.zero) {
      controller.value = target;
    } else {
      await controller.animateTo(
        target,
        duration: duration,
        curve: curve,
      );
    }
    if (generation != _generation) return;
    onSettled?.call();
  }

  /// Settles on a spring, keeping the release momentum instead of replaying a
  /// fixed curve.
  Future<void> springTo(
    double target, {
    SpringDescription spring = MotionSprings.gentle,
    double? velocity,
    VoidCallback? onSettled,
  }) async {
    final generation = ++_generation;
    await controller.animateWith(
      SpringSimulation(
        spring,
        controller.value,
        target,
        velocity ?? controller.velocity,
      ),
    );
    if (generation != _generation) return;
    onSettled?.call();
  }

  /// Plays any simulation under the same generation guard. For settles shaped
  /// by a custom curve or a bounded overshoot rather than a plain spring.
  Future<void> drive(
    Simulation simulation, {
    VoidCallback? onSettled,
  }) async {
    final generation = ++_generation;
    await controller.animateWith(simulation);
    if (generation != _generation) return;
    onSettled?.call();
  }

  /// Freezes an in-flight move where it is; a new drag picks it up there.
  void cancel() {
    _generation++;
    controller.stop();
  }

  void jumpTo(double value) {
    _generation++;
    controller.value = value;
  }
}
