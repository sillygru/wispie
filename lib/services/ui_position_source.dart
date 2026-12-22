import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:just_audio/just_audio.dart';

/// Playhead stream for anything drawn on screen.
///
/// `AudioPlayer.positionStream` leaks a periodic timer each time its last
/// listener leaves, and keeps ticking with the screen off. This one shares a
/// single timer that exists only while someone listens, audio is playing and
/// the app is visible.
extension UiPosition on AudioPlayer {
  static final Expando<_UiPositionSource> _sources = Expando();

  Stream<Duration> get uiPositionStream =>
      (_sources[this] ??= _UiPositionSource(this)).stream;
}

class _UiPositionSource with WidgetsBindingObserver {
  _UiPositionSource(this._player);

  final AudioPlayer _player;
  final Set<MultiStreamController<Duration>> _listeners = {};

  Timer? _timer;
  Duration? _timerPeriod;
  StreamSubscription<PlaybackEvent>? _eventSub;
  StreamSubscription<bool>? _playingSub;
  Duration? _last;
  bool _visible = true;

  /// One instance, so widgets can compare it to tell whether it changed.
  late final Stream<Duration> stream = Stream<Duration>.multi((controller) {
    controller.add(_player.position);
    _listeners.add(controller);
    // A paused listener would queue every tick and replay them all on resume.
    controller.onPause = _syncTimer;
    controller.onResume = () {
      controller.add(_player.position);
      _syncTimer();
    };
    controller.onCancel = () {
      _listeners.remove(controller);
      _listeners.isEmpty ? _detach() : _syncTimer();
    };
    _eventSub == null ? _attach() : _syncTimer();
  }, isBroadcast: true);

  void _attach() {
    _visible = _isVisible(WidgetsBinding.instance.lifecycleState);
    WidgetsBinding.instance.addObserver(this);
    _eventSub = _player.playbackEventStream.listen(
      (_) => _refresh(),
      // Playback errors are handled by the manager's own subscription.
      onError: (Object _, StackTrace __) {},
    );
    _playingSub = _player.playingStream.listen((_) => _refresh());
    _syncTimer();
  }

  void _detach() {
    WidgetsBinding.instance.removeObserver(this);
    _eventSub?.cancel();
    _eventSub = null;
    _playingSub?.cancel();
    _playingSub = null;
    _timer?.cancel();
    _timer = null;
    _last = null;
  }

  static bool _isVisible(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = _isVisible(state);
    if (visible == _visible) return;
    _visible = visible;
    _refresh();
  }

  void _refresh() {
    _syncTimer();
    _emit();
  }

  /// Short tracks tick faster so their progress still moves smoothly.
  Duration get _period {
    final ms = (_player.duration?.inMilliseconds ?? 160000) ~/ 800;
    return Duration(milliseconds: ms.clamp(50, 200));
  }

  void _syncTimer() {
    if (!_visible ||
        !_player.playing ||
        _listeners.every((listener) => listener.isPaused)) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    final period = _period;
    if (_timer != null && _timerPeriod == period) return;
    _timer?.cancel();
    _timerPeriod = period;
    _timer = Timer.periodic(period, (_) => _emit());
  }

  void _emit() {
    if (!_visible) return;
    final position = _player.position;
    if (position == _last) return;
    _last = position;
    for (final listener in _listeners.toList()) {
      if (!listener.isPaused) listener.add(position);
    }
  }
}
