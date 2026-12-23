import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../motion/motion.dart';
import '../tokens/app_tokens.dart';

/// First letters down the edge of an alphabetical list. Touching or dragging
/// jumps to where that letter starts.
class AlphabetRail extends StatefulWidget {
  static const double width = 24;

  /// Letters present in the list, in list order.
  final List<String> letters;
  final ValueChanged<int> onLetter;

  const AlphabetRail({
    super.key,
    required this.letters,
    required this.onLetter,
  });

  /// The letter [text] files under. Anything outside A to Z shares '#'.
  static String letterOf(String text) {
    final trimmed = text.trimLeft();
    if (trimmed.isEmpty) return '#';
    final first = trimmed[0].toUpperCase();
    return _latin.hasMatch(first) ? first : '#';
  }

  static final RegExp _latin = RegExp('[A-Z]');

  @override
  State<AlphabetRail> createState() => _AlphabetRailState();
}

class _AlphabetRailState extends State<AlphabetRail> {
  static const double _maxLetterHeight = 20;

  int? _held;

  void _touch(double dy, double height) {
    final int index = (dy / height * widget.letters.length)
        .floor()
        .clamp(0, widget.letters.length - 1);
    if (index == _held) return;
    MotionHaptics.selection();
    setState(() => _held = index);
    widget.onLetter(index);
  }

  void _release() => setState(() => _held = null);

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Semantics(
      label: context.l10n.libraryAlphabetRail,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final int count = widget.letters.length;
          final double height =
              (count * _maxLetterHeight).clamp(0.0, constraints.maxHeight);
          return Align(
            alignment: Alignment.topCenter,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragDown: (d) => _touch(d.localPosition.dy, height),
              onVerticalDragUpdate: (d) => _touch(d.localPosition.dy, height),
              onVerticalDragEnd: (_) => _release(),
              onVerticalDragCancel: _release,
              child: SizedBox(
                width: AlphabetRail.width,
                height: height,
                child: Column(
                  children: [
                    for (var i = 0; i < count; i++)
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            widget.letters[i],
                            style: AppTokens.meta(context).copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color:
                                  i == _held ? accent : AppTokens.fgSecondary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
