import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart' show PaintingContextCallback;
import 'package:flutter/widgets.dart';

/// Parks a player pane: its tickers stop while the page moves, and for as long
/// as the pane is not [visible].
///
/// Kept-alive panes stay mounted off screen with their tickers running, and any
/// running ticker redraws the whole window every vsync.
///
/// With [snapshot], a moving pane is also drawn from one texture. Impeller
/// keeps no raster cache, so otherwise every frame replays the pane's masks,
/// blurs and clips just to slide content that cannot change.
class FrozenPane extends StatefulWidget {
  const FrozenPane({
    super.key,
    required this.moving,
    required this.child,
    this.visible,
    this.snapshot = false,
    this.freshFor = Duration.zero,
  });

  final ValueListenable<bool> moving;
  final ValueListenable<bool>? visible;
  final Widget child;
  final bool snapshot;

  /// How long a pane stays live after it is first built, moving or hidden. Its
  /// providers rest with its tickers, so it could not load anything otherwise.
  final Duration freshFor;

  @override
  State<FrozenPane> createState() => _FrozenPaneState();
}

class _FrozenPaneState extends State<FrozenPane> {
  final SnapshotController _snapshot = SnapshotController();
  final _PixelSnappedSnapshotPainter _painter = _PixelSnappedSnapshotPainter();

  Timer? _fresh;

  /// Glyphs and covers seen for the first time may not be uploaded yet when a
  /// picture is taken, and it would keep the gaps. Live frames come first.
  static const int _liveFrames = 2;
  int _settling = 0;
  bool _counting = false;

  @override
  void initState() {
    super.initState();
    _settling = _liveFrames;
    if (widget.freshFor > Duration.zero) {
      _fresh = Timer(widget.freshFor, () {
        setState(() => _fresh = null);
        _syncSnapshot();
      });
    }
    widget.moving.addListener(_syncSnapshot);
    _syncSnapshot();
  }

  @override
  void didUpdateWidget(FrozenPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.moving != widget.moving) {
      oldWidget.moving.removeListener(_syncSnapshot);
      widget.moving.addListener(_syncSnapshot);
    }
    _syncSnapshot();
  }

  @override
  void dispose() {
    _fresh?.cancel();
    widget.moving.removeListener(_syncSnapshot);
    _snapshot.dispose();
    _painter.dispose();
    super.dispose();
  }

  void _syncSnapshot() {
    final wanted = widget.snapshot && widget.moving.value && _fresh == null;
    if (!wanted) {
      _snapshot.allowSnapshotting = false;
      _settling = _liveFrames;
      return;
    }
    if (_snapshot.allowSnapshotting || _counting) return;
    _countLiveFrame();
  }

  void _countLiveFrame() {
    if (_settling <= 0) {
      _snapshot.allowSnapshotting = true;
      return;
    }
    _counting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _counting = false;
      if (!mounted || _snapshot.allowSnapshotting) return;
      _settling--;
      _syncSnapshot();
    });
  }

  /// A pane that jumps to the current line or track as it comes into view must
  /// not keep showing where it used to be.
  bool _onScroll(ScrollUpdateNotification notification) {
    if (_snapshot.allowSnapshotting) _snapshot.clear();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.visible;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.moving, visible]),
      child: widget.child,
      builder: (context, child) {
        final live = _fresh != null ||
            (!widget.moving.value && (visible?.value ?? true));
        final Widget pane = TickerMode(enabled: live, child: child!);
        if (!widget.snapshot) return pane;
        return NotificationListener<ScrollUpdateNotification>(
          onNotification: _onScroll,
          child: SnapshotWidget(
            controller: _snapshot,
            // A platform view cannot be captured; such a pane just draws live.
            mode: SnapshotMode.permissive,
            autoresize: true,
            painter: _painter,
            child: pane,
          ),
        );
      },
    );
  }
}

/// Draws the pane texture with nearest sampling. The texture is 1:1 with
/// device pixels, so this keeps text exactly as crisp as the live pane at
/// fractional swipe offsets, where bilinear sampling would soften it.
class _PixelSnappedSnapshotPainter extends SnapshotPainter {
  @override
  void paint(
    PaintingContext context,
    Offset offset,
    Size size,
    PaintingContextCallback painter,
  ) {
    painter(context, offset);
  }

  @override
  void paintSnapshot(
    PaintingContext context,
    Offset offset,
    Size size,
    ui.Image image,
    Size sourceSize,
    double pixelRatio,
  ) {
    context.canvas.drawImageRect(
      image,
      Offset.zero & sourceSize,
      offset & size,
      Paint()..filterQuality = FilterQuality.none,
    );
  }

  @override
  bool shouldRepaint(covariant _PixelSnappedSnapshotPainter oldPainter) =>
      false;
}
