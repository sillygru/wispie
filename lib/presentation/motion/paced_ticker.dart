import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A ticker that only asks for the frames it is going to use.
///
/// An active [Ticker] schedules a frame every vsync, and each frame redraws the
/// whole window, so skipping work inside the callback saves almost nothing.
/// Between ticks this one stops and lets the display idle.
class PacedTicker {
  PacedTicker({
    required TickerProvider vsync,
    required this.onTick,
    required this.interval,
  }) {
    _ticker = vsync.createTicker(_handleTick);
  }

  /// Receives the time since [start], like a plain ticker's callback.
  final void Function(Duration elapsed) onTick;

  /// Time between ticks. A display slower than this ticks every vsync.
  Duration interval;

  late final Ticker _ticker;
  Timer? _wake;
  Duration? _origin;
  bool _active = false;

  bool get isActive => _active;

  void start() {
    if (_active) return;
    _active = true;
    _origin = null;
    _ticker.start();
  }

  void stop() {
    _active = false;
    _wake?.cancel();
    _wake = null;
    if (_ticker.isActive) _ticker.stop();
  }

  void dispose() {
    stop();
    _ticker.dispose();
  }

  void _handleTick(Duration _) {
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final origin = _origin ??= now;
    onTick(now - origin);
    if (!_active) return;

    final vsyncUs = _vsyncMicros();
    if (interval.inMicroseconds < vsyncUs * 1.75) return;
    _ticker.stop();
    // Wakes inside the last vsync period before the target, so the frame it
    // schedules lands on the target rather than one late.
    _wake = Timer(
      Duration(microseconds: (interval.inMicroseconds - vsyncUs * 0.6).round()),
      () {
        _wake = null;
        if (_active && !_ticker.isActive) _ticker.start();
      },
    );
  }

  static double _vsyncMicros() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    final hz = views.isEmpty ? 0.0 : views.first.display.refreshRate;
    return Duration.microsecondsPerSecond / (hz >= 24 ? hz : 60.0);
  }
}

/// Lets a controller that is not a widget own a ticker.
class DetachedTickerProvider implements TickerProvider {
  const DetachedTickerProvider();

  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}
