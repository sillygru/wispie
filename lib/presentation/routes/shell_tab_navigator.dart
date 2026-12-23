import 'package:flutter/material.dart';

import 'app_page_route.dart';

/// Gives a shell tab its own navigator, so artist, album, playlist and folder
/// pages open inside the tab and the shell's dock stays on top.
class ShellTabNavigator extends StatefulWidget {
  final String id;

  /// Every page opens inside the tab, not only a [ShellPage].
  final bool hostsEveryPage;
  final Widget child;

  const ShellTabNavigator({
    super.key,
    required this.id,
    required this.child,
    this.hostsEveryPage = false,
  });

  static final Map<String, GlobalKey<NavigatorState>> _navigators = {};

  /// The tab in front, kept current by the shell.
  static String activeId = '';

  static NavigatorState? get active => _navigators[activeId]?.currentState;

  /// Returns the tab to its first page. False when it was already there.
  static bool popToFirst(String id) {
    final navigator = _navigators[id]?.currentState;
    if (navigator == null || !navigator.canPop()) return false;
    navigator.popUntil((route) => route.isFirst);
    return true;
  }

  @override
  State<ShellTabNavigator> createState() => _ShellTabNavigatorState();
}

class _ShellTabNavigatorState extends State<ShellTabNavigator> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final _StackChangeObserver _observer =
      _StackChangeObserver(_onStackChanged);
  bool _hasInnerRoutes = false;

  @override
  void initState() {
    super.initState();
    ShellTabNavigator._navigators[widget.id] = _navigatorKey;
  }

  @override
  void dispose() {
    if (ShellTabNavigator._navigators[widget.id] == _navigatorKey) {
      ShellTabNavigator._navigators.remove(widget.id);
    }
    super.dispose();
  }

  void _onStackChanged() {
    final hasInnerRoutes = _navigatorKey.currentState?.canPop() ?? false;
    if (hasInnerRoutes != _hasInnerRoutes && mounted) {
      setState(() => _hasInnerRoutes = hasInnerRoutes);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Off while another tab or the player is in front: back belongs to them.
    final bool visible = TickerMode.valuesOf(context).enabled;
    return PopScope(
      canPop: !_hasInnerRoutes || !visible,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && visible) _navigatorKey.currentState?.maybePop();
      },
      child: ShellTabScope(
        hostsEveryPage: widget.hostsEveryPage,
        child: Navigator(
          key: _navigatorKey,
          observers: [_observer],
          onGenerateRoute: (_) =>
              AppPageRoute<void>(builder: (_) => widget.child),
        ),
      ),
    );
  }
}

class _StackChangeObserver extends NavigatorObserver {
  _StackChangeObserver(this.onChanged);

  final VoidCallback onChanged;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();
}

/// Marks the subtree of a tab's own navigator. Pages in there sit under the
/// shell's dock and mini player, so they must not draw their own.
class ShellTabScope extends InheritedWidget {
  final bool hostsEveryPage;

  const ShellTabScope({
    super.key,
    required this.hostsEveryPage,
    required super.child,
  });

  static ShellTabScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ShellTabScope>();

  static bool isEmbedded(BuildContext context) => maybeOf(context) != null;

  @override
  bool updateShouldNotify(ShellTabScope oldWidget) => false;
}
