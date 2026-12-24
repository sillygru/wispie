import 'package:flutter/material.dart';

import '../../../domain/models/listening_insights.dart';
import '../../../l10n/l10n.dart';
import '../../tokens/app_tokens.dart';
import '../../utils/stats_format.dart';
import 'share_meter.dart';
import 'stats_heading.dart';

/// Three ratios that characterise a listener rather than measure them: how much
/// of the library they have heard, how often they reach for a favourite, and
/// how quickly they skip.
///
/// Skips are the only figure here where less is better, so it fills in warning
/// instead of the accent — the one place on the screen where the colour
/// contradicts the bar next to it, which is exactly what makes it readable.
class TasteSection extends StatelessWidget {
  final ListeningInsights insights;
  final Color accent;

  const TasteSection({
    super.key,
    required this.insights,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final String? firstListen = StatsFormat.firstListen(insights);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatsHeading(l10n.statsSectionTaste),
        ShareMeter(
          label: l10n.statsLibraryExplored,
          value: _exploredLabel(l10n),
          share: insights.exploredShare,
          accent: accent,
        ),
        const SizedBox(height: AppTokens.s5),
        ShareMeter(
          label: l10n.statsPlaysFavourites,
          value: StatsFormat.percent(insights.favoriteShare),
          share: insights.favoriteShare,
          accent: accent,
        ),
        const SizedBox(height: AppTokens.s5),
        ShareMeter(
          label: l10n.statsPlaysSkipped,
          value: StatsFormat.percent(insights.skipRate),
          share: insights.skipRate,
          accent: accent,
          fill: AppTokens.warning,
        ),
        const SizedBox(height: AppTokens.s5),
        _Fact(
          label: l10n.statsAvgPlay,
          value: StatsFormat.duration(insights.averagePlay, l10n),
        ),
        // The day's time and its plays belong on one line.
        _Fact(
          label: l10n.statsOnActiveDay,
          value: l10n.statsDayTotals(
            StatsFormat.duration(insights.averageDay, l10n),
            l10n.statsPlaysCount(insights.averagePlaysPerDay),
          ),
        ),
        _Fact(
          label: l10n.statsDaysWithMusic,
          value: '${insights.activeDays}',
        ),
        _Fact(
          label: l10n.statsLongestStreak,
          value: l10n.statsStreakDays(insights.longestStreak),
        ),
        if (firstListen != null)
          _Fact(label: l10n.statsFirstListen, value: firstListen),
      ],
    );
  }

  /// Both counts, not just the percentage: "38%" of an unknown library size is
  /// a very different claim from "38%" of 4,000 tracks.
  String _exploredLabel(AppLocalizations l10n) {
    final share = StatsFormat.percent(insights.exploredShare);
    if (insights.librarySize == 0) return share;
    return l10n.statsShareOf(
      share,
      StatsFormat.compactCount(insights.librarySize),
    );
  }
}

class _Fact extends StatelessWidget {
  final String label;
  final String value;

  const _Fact({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: AppTokens.rowSubtitle(context))),
          const SizedBox(width: AppTokens.s3),
          Text(value, style: AppTokens.rowTitle(context)),
        ],
      ),
    );
  }
}
