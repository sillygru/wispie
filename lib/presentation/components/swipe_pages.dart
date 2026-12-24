import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../domain/services/panel_release.dart';
import '../../services/display_refresh_service.dart';
import '../motion/motion.dart';

/// Pages side by side that follow a sideways swipe and settle on a spring. Each
/// one is built on its first visit and then kept.
class SwipePages extends StatefulWidget {
  final ValueNotifier<int> page;
  final List<Widget> children;

  /// Reports where the pages are, for headings that follow the swipe.
  final ValueNotifier<double>? position;

  const SwipePages({
    super.key,
    required this.page,
    required this.children,
    this.position,
  });

  @override
  State<SwipePages> createState() => _SwipePagesState();
}

class _SwipePagesState extends State<SwipePages>
    with SingleTickerProviderStateMixin {
  /// How far the first and last page give when pulled outwards, in pages.
  static const double _give = 0.06;

  /// Pages per second that turn the page however short the swipe was.
  static const double _fling = 0.7;

  late final AnimationController _at = AnimationController.unbounded(
    vsync: this,
    value: widget.page.value.toDouble(),
  );
  late final Set<int> _built = {widget.page.value};
  double _width = 1;
  double _raw = 0;
  int _from = 0;
  bool _dragging = false;
  int? _blocked;

  double get _last => widget.children.length - 1;

  @override
  void initState() {
    super.initState();
    widget.page.addListener(_onPage);
    _at.addListener(_report);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled || !_at.isAnimating) return;
    // Hidden halfway: arrive now instead of on the next visit.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _at.value = widget.page.value.toDouble();
    });
  }

  @override
  void didUpdateWidget(SwipePages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page == widget.page) return;
    oldWidget.page.removeListener(_onPage);
    widget.page.addListener(_onPage);
    _onPage();
  }

  @override
  void dispose() {
    widget.page.removeListener(_onPage);
    _at.dispose();
    super.dispose();
  }

  void _report() => widget.position?.value = _at.value.clamp(0.0, _last);

  void _build(int page) {
    if (_built.contains(page)) return;
    setState(() => _built.add(page));
  }

  void _onPage() {
    _build(widget.page.value);
    if (!_dragging) _settle();
  }

  void _settle([double? velocity]) {
    final double target = widget.page.value.toDouble();
    // Out of sight nothing ticks, so the move would wait and then play late.
    if (!TickerMode.valuesOf(context).enabled ||
        MotionPolicy.read(context).reduceMotion) {
      _at.value = target;
      return;
    }
    if (_at.value == target && !_at.isAnimating) return;
    DisplayRefreshService.instance.boost120();
    MotionSprings.driveTo(
      _at,
      target,
      spring: MotionSprings.stage,
      velocity: velocity,
      onDone: () {
        if (mounted && !_dragging) _at.value = target;
      },
    );
  }

  void _onStart(DragStartDetails _) {
    _at.stop();
    _dragging = true;
    _from = widget.page.value;
    _raw = _at.value;
  }

  void _onUpdate(DragUpdateDetails details) {
    DisplayRefreshService.instance.boost120();
    _raw -= (details.primaryDelta ?? 0) / _width;
    final int towards = _raw > _from ? _from + 1 : _from - 1;
    if (towards >= 0 && towards <= _last) _build(towards);
    _at.value = PanelRelease.resist(_raw, low: 0, high: _last, room: _give);
  }

  void _onEnd([double pixelsPerSecond = 0]) {
    if (!_dragging) return;
    _dragging = false;
    final double velocity = -pixelsPerSecond / _width;
    final double moved = _at.value - _from;
    final int step = velocity.abs() > _fling
        ? velocity.sign.toInt()
        : moved.abs() > 0.3
            ? moved.sign.toInt()
            : 0;
    final int next = (_from + step).clamp(0, widget.children.length - 1);
    if (next == widget.page.value) {
      _settle(velocity);
      return;
    }
    MotionHaptics.selection();
    // The listener would start from a standstill.
    _dragging = true;
    widget.page.value = next;
    _dragging = false;
    _settle(velocity);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth;
        // A finished drag always reports its end, so no cancel to handle.
        return RawGestureDetector(
          behavior: HitTestBehavior.translucent,
          gestures: {
            _PageDragRecognizer:
                GestureRecognizerFactoryWithHandlers<_PageDragRecognizer>(
              _PageDragRecognizer.new,
              (recognizer) => recognizer
                ..blocked = (() => _blocked)
                ..allows = ((dx) => dx < 0 ? _at.value < _last : _at.value > 0)
                ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
                ..onStart = _onStart
                ..onUpdate = _onUpdate
                ..onEnd = ((details) => _onEnd(details.primaryVelocity ?? 0)),
            ),
          },
          child: ClipRect(
            child: Flow(
              delegate: _PagesDelegate(_at),
              children: [
                for (final (i, page) in widget.children.indexed)
                  if (_built.contains(i))
                    _Seat(at: _at, index: i, child: page)
                  else
                    const SizedBox.shrink(),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Put around a row that has swipes of its own: a finger that lands on it never
/// turns the page.
class SwipePagesBlock extends StatelessWidget {
  final Widget child;

  const SwipePagesBlock({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Listener(
        // The innermost listener hears a finger first, so the pages already
        // know when it reaches them.
        onPointerDown: (event) => context
            .findAncestorStateOfType<_SwipePagesState>()
            ?._blocked = event.pointer,
        child: child,
      );
}

/// Stops a page that cannot be seen.
class _Seat extends StatelessWidget {
  final Animation<double> at;
  final int index;
  final Widget child;

  const _Seat({required this.at, required this.index, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: at,
        child: child,
        builder: (context, child) {
          final bool shown = (at.value - index).abs() < 1;
          return TickerMode(
            enabled: shown,
            child: ExcludeSemantics(
              excluding: !shown,
              child: ExcludeFocus(excluding: !shown, child: child!),
            ),
          );
        },
      );
}

class _PagesDelegate extends FlowDelegate {
  final Animation<double> at;

  _PagesDelegate(this.at) : super(repaint: at);

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(constraints.biggest);

  @override
  void paintChildren(FlowPaintingContext context) {
    for (var i = 0; i < context.childCount; i++) {
      final double from = i - at.value;
      if (from.abs() >= 1) continue;
      context.paintChild(
        i,
        transform: Matrix4.translationValues(from * context.size.width, 0, 0),
      );
    }
  }

  @override
  bool shouldRepaint(_PagesDelegate oldDelegate) => oldDelegate.at != at;
}

/// Takes a clearly sideways finger a little before the rows underneath would,
/// and leaves alone any direction that has no page.
class _PageDragRecognizer extends HorizontalDragGestureRecognizer {
  _PageDragRecognizer()
      : super(
          supportedDevices: const {
            PointerDeviceKind.touch,
            PointerDeviceKind.stylus,
          },
        );

  static const double _eagerness = 0.6;
  static const double _sideways = 1.2;

  bool Function(double dx)? allows;
  int? Function()? blocked;
  double _down = 0;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      event.pointer != blocked?.call() && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _down = 0;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) _down += event.delta.dy;
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    final double dx = globalDistanceMoved;
    return dx.abs() >
            computeHitSlop(pointerDeviceKind, gestureSettings) * _eagerness &&
        dx.abs() > _down.abs() * _sideways &&
        (allows?.call(dx) ?? true);
  }
}
