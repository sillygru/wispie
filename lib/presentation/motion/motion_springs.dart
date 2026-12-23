import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// The app's physical vocabulary. A spring is interruptible: retarget it
/// mid-flight and it bends from the current value and velocity.
abstract final class MotionSprings {
  /// Press feedback: barely any overshoot. The surface dips and returns.
  static const SpringDescription snappy = SpringDescription(
    mass: 1,
    stiffness: 520,
    damping: 30,
  );

  /// Larger moving surfaces — cards, pills, sheets — where a hint of bounce
  /// reads as weight rather than nervousness.
  static const SpringDescription gentle = SpringDescription(
    mass: 1,
    stiffness: 340,
    damping: 24,
  );

  /// A deliberate pop, for confirmations and toggles.
  static const SpringDescription bouncy = SpringDescription(
    mass: 1,
    stiffness: 300,
    damping: 16,
  );

  /// Same stiffness, more damping: settles without crossing its target.
  static const SpringDescription settle = SpringDescription(
    mass: 1,
    stiffness: 520,
    damping: 46,
  );

  /// A large surface opening into a hard stop — a docked panel's travel ends at
  /// the window edge, so it cannot overshoot. Almost critically damped: it is
  /// still moving when it lands instead of crossing early and freezing against
  /// the edge for the rest of the spring.
  static const SpringDescription panel = SpringDescription(
    mass: 1,
    stiffness: 260,
    damping: 32,
  );

  /// A panel arriving where it still has room past its seat — the slide-in
  /// drawer, which is allowed to swell beyond its resting width. Lightly damped
  /// on purpose: it crests past the seat and relaxes back, so the open reads as
  /// elastic instead of the surface stopping dead.
  static const SpringDescription elastic = SpringDescription(
    mass: 1,
    stiffness: 220,
    damping: 19,
  );

  /// The player rearranging itself. A trace of overshoot, so the artwork lands
  /// with weight instead of just stopping.
  static final SpringDescription stage = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 230,
    ratio: 0.84,
  );

  /// A popup arriving from the top edge: one soft crest, then still.
  static const SpringDescription bannerIn = SpringDescription(
    mass: 1,
    stiffness: 260,
    damping: 23,
  );

  /// A popup leaving: quicker than it arrived, and never bounces.
  static final SpringDescription bannerOut = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 300,
    ratio: 0.9,
  );

  /// Scroll settle. Ratio is kept above 1 so content never oscillates at rest.
  static final SpringDescription scroll = SpringDescription.withDampingRatio(
    mass: 0.5,
    stiffness: 100,
    ratio: 1.1,
  );

  /// Springs to [target] from the controller's current value and velocity, or
  /// from the [velocity] a finger let go with. [onDone] is skipped when another
  /// move takes over first.
  static void driveTo(
    AnimationController controller,
    double target, {
    SpringDescription spring = snappy,
    Tolerance tolerance = const Tolerance(distance: 0.001, velocity: 0.01),
    double? velocity,
    VoidCallback? onDone,
  }) {
    final TickerFuture landing = controller.animateWith(
      SpringSimulation(
        spring,
        controller.value,
        target,
        velocity ?? controller.velocity,
        tolerance: tolerance,
      ),
    );
    if (onDone != null) landing.whenComplete(onDone);
  }
}
