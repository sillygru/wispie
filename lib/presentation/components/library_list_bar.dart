import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';
import '../widgets/sort_menu.dart';

/// Line above a library list: how much is in it, and the order it is in.
class LibraryListBar extends StatelessWidget {
  final String label;
  final bool showSort;

  const LibraryListBar({
    super.key,
    required this.label,
    this.showSort = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.gutter,
        0,
        AppTokens.gutter,
        AppTokens.s1,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: AppTokens.rowSubtitle(context)),
            ),
            if (showSort) const SortMenu(showLabel: true),
          ],
        ),
      ),
    );
  }
}
