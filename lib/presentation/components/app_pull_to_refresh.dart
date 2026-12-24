import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../l10n/l10n.dart';
import '../motion/motion_haptics.dart';
import '../motion/motion_physics.dart';
import '../motion/motion_policy.dart';
import '../motion/motion_springs.dart';
import '../motion/motion_tokens.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import 'app_icon.dart';

enum _Phase { pull, refresh, done, retract }

/// Tells what is on a pulled page how far it is from where it rests, for
/// anything drawn to fit the corners of the display.
class PulledPage extends InheritedWidget {
  const PulledPage._({required this.pull, required super.child});

  final Animation<double> pull;

  static PulledPage? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PulledPage>();

  static double _extent(double pull) => AppTokens.refreshRestExtent * pull;

  double get extent => _extent(pull.value);

  @override
  bool updateShouldNotify(PulledPage oldWidget) => oldWidget.pull != pull;
}

/// Slides the page's content down to make room for a mark that fills with the
/// pull. The background behind the page stays where it is.
///
/// Use the builder's physics on the page's primary vertical scrollable.
class AppPullToRefresh extends StatefulWidget {
  const AppPullToRefresh({
    super.key,
    required this.onRefresh,
    required this.builder,
  });

  final RefreshCallback onRefresh;
  final Widget Function(ScrollPhysics physics) builder;

  @override
  State<AppPullToRefresh> createState() => _AppPullToRefreshState();
}

class _AppPullToRefreshState extends State<AppPullToRefresh>
    with TickerProviderStateMixin {
  late final AnimationController _pull = AnimationController(
    vsync: this,
    upperBound: 1 + AppTokens.refreshOvershoot,
  );
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: MotionTokens.linger,
  );
  late final _RefreshScrollPhysics _physics = _RefreshScrollPhysics(
    consumeLeadingDrag: _consumeLeadingDrag,
    parent: const AlwaysScrollableScrollPhysics(),
  );
  _Phase _phase = _Phase.pull;
  bool _tracking = false;
  double _progress = 0;

  bool get _busy => _phase == _Phase.refresh || _phase == _Phase.done;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateWave(MotionPolicy.of(context));
  }

  @override
  void dispose() {
    _wave.dispose();
    _pull.dispose();
    super.dispose();
  }

  void _updateWave(MotionPolicy motion) {
    if (_phase == _Phase.refresh && motion.animates) {
      if (!_wave.isAnimating) _wave.repeat();
    } else {
      _wave.reset();
    }
  }

  void _settle(double target, MotionPolicy motion) {
    if (motion.animates) {
      _pull.animateWith(
        ScrollSpringSimulation(
          target == 0 ? MotionSprings.settle : MotionSprings.elastic,
          _pull.value,
          target,
          _pull.velocity,
          tolerance: const Tolerance(distance: 0.001, velocity: 0.01),
        ),
      );
    } else {
      _pull.value = target;
    }
  }

  void _trackProgress(double progress) {
    final wasArmed = _progress >= 1;
    _progress = math.max(0, progress);
    if (!wasArmed && progress >= 1) MotionHaptics.selection();

    // Past the release point, the same extra pull buys less travel.
    final excess = math.max(0.0, _progress - 1) * AppTokens.refreshOverpull;
    final room = AppTokens.refreshOvershoot;
    _pull.value = math.min(_progress, 1) + room * excess / (room + excess);
  }

  void _endPull() {
    _tracking = false;
    if (_progress >= 1) {
      unawaited(_refresh());
    } else {
      _settle(0, MotionPolicy.read(context));
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axisDirection != AxisDirection.down ||
        _busy) {
      return false;
    }

    switch (notification) {
      case ScrollStartNotification(
            :final dragDetails,
            metrics: final metrics,
          )
          when dragDetails != null && metrics.extentBefore == 0:
        _tracking = true;
        // A new pull can catch the surface on its way back.
        _progress = _pull.value < 1 ? _pull.value : 0;
        if (_progress > 0) _pull.stop();
        if (_phase != _Phase.pull) setState(() => _phase = _Phase.pull);
      case ScrollUpdateNotification(dragDetails: null) when _tracking:
        _endPull();
      case ScrollEndNotification() when _tracking:
        _endPull();
      default:
        break;
    }
    return false;
  }

  double _consumeLeadingDrag(double delta) {
    if (!_tracking) return delta;
    final distance = _progress * AppTokens.refreshTrigger + delta;
    _trackProgress(distance / AppTokens.refreshTrigger);
    return math.min(0, distance);
  }

  Future<void> _refresh() async {
    if (_busy) return;
    _tracking = false;
    final motion = MotionPolicy.read(context);
    setState(() => _phase = _Phase.refresh);
    _settle(1, motion);
    _updateWave(motion);

    try {
      await Future.wait([
        Future<void>.sync(widget.onRefresh),
        // One full wave, so a quick refresh does not blink.
        if (motion.animates) Future<void>.delayed(MotionTokens.linger),
      ]);
      if (mounted) {
        setState(() => _phase = _Phase.done);
        _updateWave(motion);
        await Future<void>.delayed(MotionTokens.long);
      }
    } finally {
      if (mounted) {
        final motion = MotionPolicy.read(context);
        // Only a refresh that worked keeps its tick on the way back.
        setState(
          () => _phase = _phase == _Phase.done ? _Phase.retract : _Phase.pull,
        );
        _updateWave(motion);
        _settle(0, motion);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Semantics(
      customSemanticsActions: {
        if (!_busy)
          CustomSemanticsAction(label: l10n.actionRefresh): () =>
              unawaited(_refresh()),
      },
      child: Listener(
        onPointerCancel: (_) {
          if (!_tracking) return;
          _tracking = false;
          _settle(0, MotionPolicy.read(context));
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: AnimatedBuilder(
            animation: _pull,
            child: NotificationListener<OverscrollIndicatorNotification>(
              onNotification: (notification) {
                if (notification.depth == 0 && notification.leading) {
                  notification.disallowIndicator();
                }
                return false;
              },
              child: PulledPage._(
                pull: _pull,
                child: RepaintBoundary(child: widget.builder(_physics)),
              ),
            ),
            builder: (context, page) {
              final extent = PulledPage._extent(_pull.value);
              return ClipRect(
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    if (extent > 0)
                      Positioned(
                        top: MediaQuery.paddingOf(context).top,
                        left: 0,
                        right: 0,
                        height: AppTokens.refreshRestExtent,
                        child: IgnorePointer(
                          child: _RefreshMark(
                            progress: _pull.value,
                            phase: _phase,
                            wave: _wave,
                          ),
                        ),
                      ),
                    Transform.translate(
                      offset: Offset(0, extent),
                      child: page,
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

class _RefreshScrollPhysics extends MotionScrollPhysics {
  const _RefreshScrollPhysics({
    required this.consumeLeadingDrag,
    super.parent,
  });

  final double Function(double delta) consumeLeadingDrag;

  @override
  _RefreshScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _RefreshScrollPhysics(
        consumeLeadingDrag: consumeLeadingDrag,
        parent: buildParent(ancestor),
      );

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (position.pixels == position.minScrollExtent) {
      // Give the pulled page the return drag before scrolling the list.
      offset = consumeLeadingDrag(offset);
    }
    return offset == 0 ? 0 : super.applyPhysicsToUserOffset(position, offset);
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (value < position.minScrollExtent && value < position.pixels) {
      return value - math.min(position.pixels, position.minScrollExtent);
    }
    return super.applyBoundaryConditions(position, value);
  }
}

class _RefreshMark extends StatelessWidget {
  const _RefreshMark({
    required this.progress,
    required this.phase,
    required this.wave,
  });

  final double progress;
  final _Phase phase;
  final Animation<double> wave;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final armed = progress >= 1;
    final done = phase == _Phase.done || phase == _Phase.retract;
    final label = switch (phase) {
      _Phase.pull => armed ? l10n.refreshRelease : l10n.refreshPull,
      _Phase.refresh => l10n.refreshLoading,
      _Phase.done || _Phase.retract => l10n.refreshDone,
    };

    return Semantics(
      liveRegion: armed || phase != _Phase.pull,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        // Clear of the content before it shows.
        opacity: (progress * 2 - 0.6).clamp(0.0, 1.0),
        child: Center(
          child: AnimatedSwitcher(
            duration: MotionPolicy.of(context).duration(MotionTokens.fast),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(scale: animation, child: child),
            ),
            child: done
                ? AppIcon(
                    AppIcons.tick,
                    size: AppTokens.s5,
                    color: colors.primary,
                    strokeWidth: AppTokens.iconStrokeEmphasis,
                  )
                : RepaintBoundary(
                    child: CustomPaint(
                      size: const Size(
                        AppTokens.refreshWaveWidth,
                        AppTokens.s5,
                      ),
                      painter: _RefreshWave(
                        accent: colors.primary,
                        track: colors.onSurface.withValues(
                          alpha: AppTokens.refreshTrackAlpha,
                        ),
                        progress: progress.clamp(0, 1),
                        loading: phase == _Phase.refresh,
                        wave: wave,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _RefreshWave extends CustomPainter {
  _RefreshWave({
    required this.accent,
    required this.track,
    required this.progress,
    required this.loading,
    required this.wave,
  }) : super(repaint: wave);

  static const _levels = [0.30, 0.54, 0.72, 1.0, 0.76, 0.50, 0.34];
  final Color accent;
  final Color track;
  final double progress;
  final bool loading;
  final Animation<double> wave;

  @override
  void paint(Canvas canvas, Size size) {
    final trackPaint = Paint()..color = track;
    final accentPaint = Paint()..color = accent;
    final step = size.width / _levels.length;
    final barWidth = step / 2;
    final radius = Radius.circular(barWidth / 2);
    for (var index = 0; index < _levels.length; index++) {
      final height = size.height * _levels[index];
      final bar = Rect.fromCenter(
        center: Offset(step * (index + 0.5), size.height / 2),
        width: barWidth,
        height: height,
      );
      if (!loading) {
        canvas.drawRRect(RRect.fromRectAndRadius(bar, radius), trackPaint);
      }

      final fill = loading
          ? 0.74 + 0.26 * math.sin(math.pi * (2 * wave.value - index / 3))
          : (progress * _levels.length - index).clamp(0.0, 1.0);
      if (fill == 0) continue;
      final filledBar = loading
          ? Rect.fromCenter(
              center: bar.center,
              width: bar.width,
              height: bar.height * fill,
            )
          : Rect.fromLTRB(
              bar.left,
              bar.bottom - bar.height * fill,
              bar.right,
              bar.bottom,
            );
      canvas.drawRRect(RRect.fromRectAndRadius(filledBar, radius), accentPaint);
    }
  }

  @override
  bool shouldRepaint(_RefreshWave oldDelegate) =>
      accent != oldDelegate.accent ||
      track != oldDelegate.track ||
      progress != oldDelegate.progress ||
      loading != oldDelegate.loading ||
      wave != oldDelegate.wave;
}
