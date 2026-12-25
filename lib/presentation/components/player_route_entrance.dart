import 'package:flutter/material.dart';

import '../player_panel/player_panel.dart';
import '../tokens/player_tokens.dart';

/// Holds the player's top bar back while the player sheet opens, then lifts it in once the
/// sheet is mostly up. Otherwise it sits at the top of the sheet and is on
/// screen from the first frame, right where the mini player is.
class PlayerRouteEntrance extends StatelessWidget {
  final Widget child;

  const PlayerRouteEntrance({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    // The player is not a route, so the entrance follows the panel's own value.
    final Animation<double>? route = PlayerPanel.controller?.progress;
    if (route == null) return child;
    return AnimatedBuilder(
      animation: route,
      child: child,
      builder: (context, child) {
        final double t =
            PlayerTokens.cStandard.transform(route.value.clamp(0.0, 1.0));
        // Same structure at every value so the bar never remounts.
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * PlayerTokens.s3),
            child: Transform.scale(scale: 0.94 + 0.06 * t, child: child),
          ),
        );
      },
    );
  }
}
