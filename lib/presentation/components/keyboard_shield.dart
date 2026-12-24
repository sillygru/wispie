import 'package:flutter/widgets.dart';

/// Keeps the keyboard's movement from a page that has another one on top.
///
/// The keyboard changes [MediaQueryData.viewInsets] on every frame it moves,
/// and everything reading [MediaQuery] rebuilds with it, seen or not.
class KeyboardShield extends StatelessWidget {
  final Widget child;

  const KeyboardShield({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final MediaQueryData data = MediaQuery.of(context);
    final bool covered = !(ModalRoute.isCurrentOf(context) ?? true);
    return MediaQuery(
      data: covered
          ? data.copyWith(
              viewInsets: EdgeInsets.zero,
              // The part of the padding the keyboard covers counts as gone.
              padding: data.viewPadding,
            )
          : data,
      child: child,
    );
  }
}
