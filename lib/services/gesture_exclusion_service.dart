import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Takes screen-edge strips back from Android's system back gesture, so an
/// in-app edge swipe (the drawer) is not eaten by back or its predictive-back
/// preview. Android honours at most [maxEdgeHeight] dp per edge.
class GestureExclusionService {
  GestureExclusionService._();

  static const double maxEdgeHeight = 200;
  static const MethodChannel _channel = MethodChannel('wispie/app');

  static List<int>? _last;

  /// [rect] is in logical pixels relative to the window; null clears.
  static void setLeftEdge(Rect? rect, double devicePixelRatio) {
    if (kIsWeb || !Platform.isAndroid) return;
    final List<int>? next = rect == null
        ? null
        : [
            (rect.left * devicePixelRatio).floor(),
            (rect.top * devicePixelRatio).floor(),
            (rect.right * devicePixelRatio).ceil(),
            (rect.bottom * devicePixelRatio).ceil(),
          ];
    if (listEquals(next, _last)) return;
    _last = next;
    _channel.invokeMethod<void>('setGestureExclusion',
        [if (next != null) next]).catchError((Object _) {});
  }
}
