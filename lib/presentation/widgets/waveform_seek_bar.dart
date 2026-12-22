import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../services/waveform_service.dart';
import '../motion/motion.dart';
import 'duration_display.dart';

abstract class WaveformSeekBar extends ConsumerStatefulWidget {
  final String filename;
  final String path;
  final Duration total;
  final Function(Duration) onSeek;
  final Stream<Duration>? positionStream;

  /// Set for a streamed track: the bars then follow its download, and [path]
  /// may be empty until the download completes.
  final String? youtubeId;

  const WaveformSeekBar({
    super.key,
    required this.filename,
    required this.path,
    required this.total,
    required this.onSeek,
    this.positionStream,
    this.youtubeId,
  });
}

/// Seeking, loading and reveal shared by the waveform bars. A design supplies
/// its bar spacing, its painter and its time labels.
abstract class WaveformSeekBarState<T extends WaveformSeekBar>
    extends ConsumerState<T>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  /// Distance between bar starts, which is also the haptic grid.
  @protected
  double get barStep;

  @protected
  Widget buildWaveform(BuildContext context, Size size);

  @protected
  Widget buildTimeLabels(BuildContext context);

  @protected
  void onActiveChanged() {}

  List<double>? peaks;
  late AnimationController revealController;
  late AnimationController _scrubController;
  late Animation<double> scrubAnimation;
  Duration _dragOriginDuration = Duration.zero;
  final ValueNotifier<int?> scrubDelta = ValueNotifier<int?>(null);

  double? _dragPosition;
  int? _lastHapticBarIndex;
  StreamSubscription<Duration>? _positionSubscription;
  DateTime? _lastPositionUpdate;
  final ValueNotifier<Duration> positionNotifier = ValueNotifier(Duration.zero);
  final ValueNotifier<double?> dragPositionNotifier = ValueNotifier(null);
  String formattedTotalTime = '';
  int _loadToken = 0;
  StreamSubscription<List<double>>? _waveformSubscription;
  TextStyle? labelStyle;
  bool appActive = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appActive = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    formattedTotalTime = DurationFormatter.clock(widget.total);
    revealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: 0.0,
    );
    _scrubController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      value: 0.0,
    );
    scrubAnimation = CurvedAnimation(
      parent: _scrubController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scheduleWaveformLoad();
    });
    _subscribeToPositionStream();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _waveformSubscription?.cancel();
    _loadToken++;
    revealController.dispose();
    _scrubController.dispose();
    scrubDelta.dispose();
    _positionSubscription?.cancel();
    positionNotifier.dispose();
    dragPositionNotifier.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (appActive == active) return;
    appActive = active;
    onActiveChanged();
    if (active) {
      _positionSubscription?.resume();
      final player = ref.read(audioPlayerManagerProvider).player;
      positionNotifier.value = player.position;
    } else {
      _positionSubscription?.pause();
    }
  }

  void _subscribeToPositionStream() {
    _positionSubscription?.cancel();
    if (widget.positionStream == null) return;

    _positionSubscription = widget.positionStream!.listen((position) {
      if (!appActive) return;
      final now = DateTime.now();
      if (_lastPositionUpdate == null ||
          now.difference(_lastPositionUpdate!).inMilliseconds >= 120) {
        _lastPositionUpdate = now;
        positionNotifier.value = position;
      }
    });

    if (!appActive) {
      _positionSubscription?.pause();
    }
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filename != widget.filename) {
      _loadToken++;
      _waveformSubscription?.cancel();
      _waveformSubscription = null;
      positionNotifier.value = Duration.zero;
      labelStyle = null;
      peaks = null;
      revealController.stop();
      revealController.value = 0.0;

      _scheduleWaveformLoad();
    }

    if (oldWidget.total != widget.total) {
      formattedTotalTime = DurationFormatter.clock(widget.total);
    }

    if (oldWidget.positionStream != widget.positionStream) {
      _subscribeToPositionStream();
    }
  }

  bool get _hasSource =>
      widget.filename.isNotEmpty &&
      (widget.path.isNotEmpty || (widget.youtubeId?.isNotEmpty ?? false));

  Future<void> _scheduleWaveformLoad() async {
    if (!_hasSource) return;

    final currentFilename = widget.filename;
    final token = ++_loadToken;
    final waveformService = ref.read(waveformServiceProvider);

    // Already decoded this session: paint it immediately with a fast left-to-right sweep
    final inMemory = waveformService.cachedWaveformSync(currentFilename);
    if (inMemory != null && inMemory.isNotEmpty && mounted) {
      setState(() {
        peaks = inMemory;
      });
      _animateRevealFast();
      return;
    }

    final isCached = await waveformService.isWaveformCached(currentFilename);
    if (!mounted || widget.filename != currentFilename || token != _loadToken) {
      return;
    }

    // Cached on disk: load now with fast sweep
    if (isCached) {
      await _loadWaveform(isCached: true);
      return;
    }

    // Uncached: start decoding in real-time immediately as playback begins
    await _loadWaveform(isCached: false);
  }

  Future<void> _loadWaveform({required bool isCached}) async {
    if (!_hasSource) return;

    final token = _loadToken;
    final currentFilename = widget.filename;
    final waveformService = ref.read(waveformServiceProvider);

    _waveformSubscription?.cancel();
    _waveformSubscription = waveformService
        .getWaveformProgressive(
      widget.filename,
      widget.path,
      widget.total,
      youtubeId: widget.youtubeId,
    )
        .listen((next) {
      if (!mounted ||
          widget.filename != currentFilename ||
          token != _loadToken) {
        return;
      }

      // Shorter snapshot should never replace a longer one
      if (peaks != null && next.length < peaks!.length) return;

      setState(() {
        peaks = next;
      });

      if (isCached || next.length >= WaveformService.targetWaveformSamples) {
        // Full waveform available: fast left-to-right sweep
        if (revealController.value < 1.0) {
          if (isCached && revealController.value == 0.0) {
            _animateRevealFast();
          } else {
            _animateRevealTo(1.0, isComplete: true);
          }
        }
      } else {
        // Progressive CPU decode in real-time: smooth expansion to current fraction
        final target = (next.length / WaveformService.targetWaveformSamples)
            .clamp(0.0, 1.0);
        if (target > revealController.value) {
          _animateRevealTo(target, isComplete: false);
        }
      }
    }, onError: (e) {
      debugPrint('WaveformSeekBar: load failed: $e');
    });
  }

  /// Fast left-to-right sweep for cached waveforms
  void _animateRevealFast() {
    revealController.stop();
    revealController.value = 0.0;
    revealController.animateTo(
      1.0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  /// Smoothly advances the expansion front as CPU yields new PCM data
  void _animateRevealTo(double target, {required bool isComplete}) {
    final current = revealController.value;
    if (target <= current) return;
    final delta = (target - current).clamp(0.0, 1.0);
    final int ms;
    final Curve curve;
    if (isComplete) {
      ms = (delta * 350).clamp(120, 240).round();
      curve = Curves.easeOutCubic;
    } else {
      ms = (delta * 500).clamp(80, 200).round();
      curve = Curves.easeOutQuad;
    }
    revealController.animateTo(
      target,
      duration: Duration(milliseconds: ms),
      curve: curve,
    );
  }

  int _calculateBarIndex(double x, double width) {
    final totalBars = (width / barStep).floor();
    if (totalBars <= 0) return 0;
    return (x.clamp(0.0, width) / barStep).floor().clamp(0, totalBars - 1);
  }

  void _updateScrubDelta(double targetPercent) {
    if (widget.total.inMilliseconds <= 0) {
      scrubDelta.value = 0;
      return;
    }
    final targetMs = (widget.total.inMilliseconds * targetPercent).round();
    final deltaMs = targetMs - _dragOriginDuration.inMilliseconds;
    final deltaSec = (deltaMs / 1000).round();
    scrubDelta.value = deltaSec;
  }

  @override
  Widget build(BuildContext context) {
    labelStyle ??= TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.bold,
      fontSize: 12,
    );
    if (formattedTotalTime.isEmpty || formattedTotalTime == '0:00') {
      formattedTotalTime = DurationFormatter.clock(widget.total);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (details) {
            final box = context.findRenderObject() as RenderBox;
            final x = details.localPosition.dx;
            _dragPosition = (x / box.size.width).clamp(0.0, 1.0);
            dragPositionNotifier.value = _dragPosition;
            _dragOriginDuration = positionNotifier.value;
            _updateScrubDelta(_dragPosition!);
            _scrubController.forward();
            _lastHapticBarIndex = _calculateBarIndex(x, box.size.width);
          },
          onHorizontalDragUpdate: (details) {
            final box = context.findRenderObject() as RenderBox;
            final x = details.localPosition.dx;
            _dragPosition = (x / box.size.width).clamp(0.0, 1.0);
            dragPositionNotifier.value = _dragPosition;
            _updateScrubDelta(_dragPosition!);
            final currentBar = _calculateBarIndex(x, box.size.width);
            if (_lastHapticBarIndex != null &&
                currentBar != _lastHapticBarIndex) {
              if (ref.read(settingsProvider).waveformHapticsEnabled) {
                MotionHaptics.selection();
              }
            }
            _lastHapticBarIndex = currentBar;
          },
          onHorizontalDragEnd: (details) {
            _lastHapticBarIndex = null;
            _scrubController.reverse();
            if (_dragPosition != null) {
              widget.onSeek(widget.total * _dragPosition!);
            }
            _dragPosition = null;
            dragPositionNotifier.value = null;
            scrubDelta.value = null;
          },
          onHorizontalDragCancel: () {
            _lastHapticBarIndex = null;
            _scrubController.reverse();
            _dragPosition = null;
            dragPositionNotifier.value = null;
            scrubDelta.value = null;
          },
          onTapUp: (details) {
            _lastHapticBarIndex = null;
            _scrubController.reverse();
            final box = context.findRenderObject() as RenderBox;
            final x = details.localPosition.dx.clamp(0.0, box.size.width);
            final percent = (x / box.size.width).clamp(0.0, 1.0);
            _dragPosition = null;
            dragPositionNotifier.value = null;
            scrubDelta.value = null;
            widget.onSeek(widget.total * percent);
          },
          onTapDown: (details) {
            final box = context.findRenderObject() as RenderBox;
            final x = details.localPosition.dx.clamp(0.0, box.size.width);
            final percent = (x / box.size.width).clamp(0.0, 1.0);
            _dragPosition = percent;
            dragPositionNotifier.value = percent;
            _dragOriginDuration = positionNotifier.value;
            _updateScrubDelta(percent);
            _scrubController.forward();
            _lastHapticBarIndex = _calculateBarIndex(x, box.size.width);
          },
          onTapCancel: () {
            _lastHapticBarIndex = null;
            _scrubController.reverse();
            _dragPosition = null;
            dragPositionNotifier.value = null;
            scrubDelta.value = null;
          },
          child: Container(
            height: 60,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return AnimatedBuilder(
                  animation: revealController,
                  builder: (context, child) {
                    return RepaintBoundary(
                      child: buildWaveform(
                        context,
                        Size(constraints.maxWidth, constraints.maxHeight),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
        buildTimeLabels(context),
      ],
    );
  }
}

/// Elapsed and total time. While scrubbing they drop to make room for a chip
/// with the distance from where the drag began.
class WaveformTimeLabels extends StatelessWidget {
  final Animation<double> scrubAnimation;
  final ValueNotifier<int?> scrubDelta;
  final ValueNotifier<double?> dragPosition;
  final ValueNotifier<Duration> position;
  final Duration total;
  final String formattedTotal;
  final TextStyle? style;

  /// The chip for a delta in seconds.
  final Widget Function(BuildContext context, int delta) chipBuilder;

  const WaveformTimeLabels({
    super.key,
    required this.scrubAnimation,
    required this.scrubDelta,
    required this.dragPosition,
    required this.position,
    required this.total,
    required this.formattedTotal,
    required this.style,
    required this.chipBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: scrubAnimation,
      builder: (context, _) {
        final animValue = scrubAnimation.value;
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            if (animValue > 0.01)
              Positioned(
                top: -3.0,
                child: Opacity(
                  opacity: animValue.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: 0.85 + (0.15 * animValue),
                    child: ValueListenableBuilder<int?>(
                      valueListenable: scrubDelta,
                      builder: (context, delta, _) =>
                          chipBuilder(context, delta ?? 0),
                    ),
                  ),
                ),
              ),
            Transform.translate(
              offset: Offset(0, animValue * 11.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  ListenableBuilder(
                    listenable: Listenable.merge([dragPosition, position]),
                    builder: (context, _) {
                      final drag = dragPosition.value;
                      return Text(
                        DurationFormatter.clock(
                          drag != null ? total * drag : position.value,
                        ),
                        style: style,
                      );
                    },
                  ),
                  Text(formattedTotal, style: style),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
