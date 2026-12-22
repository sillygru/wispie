import 'dart:async';

import 'package:flutter/widgets.dart';

/// Defers heavy work until the enclosing route stops animating, so a decode or
/// analysis does not compete with the transition. Waiters complete on dispose.
mixin RouteSettledMixin<T extends StatefulWidget> on State<T> {
  final Set<Completer<void>> _pendingSettle = <Completer<void>>{};

  /// Resolves when the route is no longer animating (immediately if it already
  /// settled).
  Future<void> whenRouteSettled() {
    final Animation<double>? animation = ModalRoute.of(context)?.animation;
    if (animation == null || animation.isCompleted) {
      return Future<void>.value();
    }

    final completer = Completer<void>();
    _pendingSettle.add(completer);

    void listener(AnimationStatus status) {
      if (status != AnimationStatus.completed &&
          status != AnimationStatus.dismissed) {
        return;
      }
      animation.removeStatusListener(listener);
      if (_pendingSettle.remove(completer) && !completer.isCompleted) {
        completer.complete();
      }
    }

    animation.addStatusListener(listener);
    return completer.future;
  }

  @override
  void dispose() {
    for (final completer in _pendingSettle) {
      if (!completer.isCompleted) completer.complete();
    }
    _pendingSettle.clear();
    super.dispose();
  }
}
