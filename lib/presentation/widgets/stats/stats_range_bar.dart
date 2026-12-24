import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/insights_provider.dart';
import '../../components/app_chip.dart';
import '../../../domain/models/listening_insights.dart';
import '../../../l10n/l10n.dart';
import '../../motion/motion.dart';
import '../../tokens/app_tokens.dart';
import '../../utils/wide_layout.dart';

/// Picks how far back the listening screen looks. Runs to the screen's edges.
class StatsRangeBar extends ConsumerWidget {
  const StatsRangeBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(statsRangeProvider);

    final l10n = context.l10n;
    final double gutter = WideLayoutGutter.of(context);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const MotionScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        gutter,
        AppTokens.s2,
        gutter,
        AppTokens.s5,
      ),
      child: Row(
        spacing: AppTokens.s1 + 2,
        children: [
          for (final range in StatsRange.values)
            AppChip(
              label: switch (range) {
                StatsRange.week => l10n.statsRangeWeek,
                StatsRange.month => l10n.statsRangeMonth,
                StatsRange.quarter => l10n.statsRangeQuarter,
                StatsRange.year => l10n.statsRangeYear,
                StatsRange.allTime => l10n.statsRangeAll,
              },
              selected: range == selected,
              onTap: () => ref.read(statsRangeProvider.notifier).select(range),
            ),
        ],
      ),
    );
  }
}
