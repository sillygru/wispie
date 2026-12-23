import 'package:flutter/material.dart';

import '../motion/frozen_pane.dart';
import '../motion/motion.dart';
import '../player_panel/player_panel.dart';
import '../utils/wide_layout.dart';
import 'shell_tab_navigator.dart';

/// The one sub-screen transition for the whole app: the new page fades in over
/// a short slide, and the page under it stays still.
///
/// Both pages are drawn from one texture while it runs, so the cost of a frame
/// does not depend on how much either page draws.
///
/// Push with `context.pushApp(SomeScreen())`.
class AppPageRoute<T> extends PageRoute<T> {
  AppPageRoute({
    required this.builder,
    super.settings,
    super.fullscreenDialog,
  });

  final WidgetBuilder builder;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  bool get opaque => true;

  @override
  Duration get transitionDuration => MotionTokens.medium;

  @override
  Duration get reverseTransitionDuration => MotionTokens.exit;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return builder(context);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      _PageTransition(
        animation: animation,
        secondaryAnimation: secondaryAnimation,
        child: child,
      );
}

class _PageTransition extends StatefulWidget {
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  const _PageTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  @override
  State<_PageTransition> createState() => _PageTransitionState();
}

class _PageTransitionState extends State<_PageTransition> {
  static const double _travel = 28;

  late final ValueNotifier<bool> _moving = ValueNotifier(_isMoving);
  late CurvedAnimation _slide;
  late CurvedAnimation _fade;

  bool get _isMoving =>
      widget.animation.isAnimating || widget.secondaryAnimation.isAnimating;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(_PageTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation == widget.animation &&
        oldWidget.secondaryAnimation == widget.secondaryAnimation) {
      return;
    }
    _detach(oldWidget);
    _attach();
  }

  @override
  void dispose() {
    _detach(widget);
    _moving.dispose();
    super.dispose();
  }

  void _attach() {
    widget.animation.addStatusListener(_onStatus);
    widget.secondaryAnimation.addStatusListener(_onStatus);
    _slide = CurvedAnimation(
      parent: widget.animation,
      curve: MotionTokens.standardCurve,
      reverseCurve: Curves.easeInCubic,
    );
    // Solid well before the slide lands, so two pages are never read at once.
    _fade = CurvedAnimation(
      parent: widget.animation,
      curve: const Interval(0, 0.6, curve: Curves.easeOut),
    );
  }

  void _detach(_PageTransition from) {
    from.animation.removeStatusListener(_onStatus);
    from.secondaryAnimation.removeStatusListener(_onStatus);
    _slide.dispose();
    _fade.dispose();
  }

  void _onStatus(AnimationStatus _) => _moving.value = _isMoving;

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: AnimatedBuilder(
        animation: _slide,
        builder: (context, child) => Transform.translate(
          offset: Offset((1 - _slide.value) * _travel, 0),
          child: child,
        ),
        child: FrozenPane(
          moving: _moving,
          snapshot: true,
          child: widget.child,
        ),
      ),
    );
  }
}

/// A page that belongs to the tab it was opened from: it opens under the
/// shell's dock, so search and the tabs stay in reach.
abstract interface class ShellPage {}

/// Push [page] with the app's shared [AppPageRoute] transition.
extension AppNavigation on BuildContext {
  Future<T?> pushApp<T>(Widget page, {bool fullscreenDialog = false}) {
    return _navigatorFor(page).push<T>(
      AppPageRoute<T>(
        builder: (_) => page,
        fullscreenDialog: fullscreenDialog,
      ),
    );
  }

  NavigatorState _navigatorFor(Widget page) {
    final scope = ShellTabScope.maybeOf(this);
    if (scope != null && scope.hostsEveryPage) return Navigator.of(this);
    final root = Navigator.of(this, rootNavigator: true);
    if (page is! ShellPage || WideLayout.isWide(this)) return root;
    if (scope != null) return Navigator.of(this);
    // From the player or its menus, which sit over the shell. A page pushed
    // above the shell keeps its own stack.
    if (!(ModalRoute.of(this)?.isFirst ?? true)) return root;
    final tab = ShellTabNavigator.active;
    if (tab == null) return root;
    if (PlayerPanel.isOpen) PlayerPanel.close();
    return tab;
  }
}
