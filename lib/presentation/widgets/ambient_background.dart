import 'package:flutter/material.dart';

import '../tokens/app_palette.dart';

/// The app-wide backdrop: one flat page colour.
class AmbientLayer extends StatelessWidget {
  const AmbientLayer({super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(color: context.palette.page);
}

/// Wraps [child] over the [AmbientLayer], for the root shell. Sub-screens reach
/// for `AmbientScaffold` instead.
class AmbientBackground extends StatelessWidget {
  final Widget child;

  const AmbientBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Stack(
        children: [const Positioned.fill(child: AmbientLayer()), child],
      );
}
