import 'package:flutter/widgets.dart';

/// One answer to "how long should this take?" and "may this run at all?".
/// Reduced motion never disables an interaction, only its visual transition.
class MotionPolicy {
  const MotionPolicy({this.reduceMotion = false});

  /// The platform setting, or an explicit app/test override.
  final bool reduceMotion;

  /// Everything animates.
  static const MotionPolicy full = MotionPolicy();

  /// For code that runs above the app's [MediaQuery] — the root theme tween,
  /// mainly. Prefer [of] everywhere else.
  factory MotionPolicy.fromPlatform() {
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    return MotionPolicy(reduceMotion: features.disableAnimations);
  }

  static MotionPolicy of(BuildContext context) {
    final override =
        context.dependOnInheritedWidgetOfExactType<MotionScope>()?.policy;
    if (override != null) return override;
    return MotionPolicy(
      reduceMotion: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
    );
  }

  /// A one-shot read, for callbacks that run outside build.
  static MotionPolicy read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<MotionScope>();
    if (scope != null) return scope.policy;
    return MotionPolicy(
      reduceMotion: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
    );
  }

  static bool isReduced(BuildContext context) => read(context).reduceMotion;

  bool get animates => !reduceMotion;

  /// [duration], or zero when motion is reduced.
  Duration duration(Duration duration) =>
      reduceMotion ? Duration.zero : duration;
}

/// Applies a [MotionPolicy] to a subtree, overriding the platform flag without
/// touching a single animation call site.
class MotionScope extends InheritedWidget {
  const MotionScope({
    super.key,
    required this.policy,
    required super.child,
  });

  final MotionPolicy policy;

  @override
  bool updateShouldNotify(MotionScope oldWidget) =>
      oldWidget.policy.reduceMotion != policy.reduceMotion;
}
