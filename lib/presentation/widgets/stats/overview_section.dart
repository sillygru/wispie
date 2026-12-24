import 'package:flutter/material.dart';

import '../../../domain/models/listening_insights.dart';
import '../../../l10n/l10n.dart';
import '../../tokens/app_tokens.dart';
import '../../utils/stats_format.dart';
import 'bar_series_chart.dart';

/// How long, compared with before, on which days, and how often. While a finger
/// is on the chart the headline shows that day instead.
class OverviewSection extends StatefulWidget {
  final ListeningInsights insights;
  final Color accent;

  const OverviewSection({
    super.key,
    required this.insights,
    required this.accent,
  });

  @override
  State<OverviewSection> createState() => _OverviewSectionState();
}

class _OverviewSectionState extends State<OverviewSection> {
  int? _selected;

  @override
  void didUpdateWidget(OverviewSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.insights != widget.insights) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final insights = widget.insights;
    final points = StatsFormat.recordedTrend(insights);
    final TrendPoint? touched = _selected == null ? null : points[_selected!];
    final TrendPoint? peak = insights.peakTrendPoint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            StatsFormat.duration(touched?.listened ?? insights.listened, l10n),
            style: AppTokens.display(context),
          ),
        ),
        const SizedBox(height: AppTokens.s1),
        Text(
          touched == null
              ? StatsFormat.comparison(insights, l10n)
              : l10n.statsReadout(
                  touched.caption,
                  l10n.statsPlaysCount(touched.plays),
                ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTokens.rowSubtitle(context),
        ),
        if (points.length > 1) ...[
          const SizedBox(height: AppTokens.s5),
          BarSeriesChart(
            values: [
              for (final point in points)
                point.listened.inMilliseconds.toDouble(),
            ],
            labels: StatsFormat.trendTicks(insights, points, l10n),
            peakIndex: peak == null ? null : points.indexOf(peak),
            selectedIndex: _selected,
            accent: widget.accent,
            height: AppTokens.chartHeight,
            onSelect: (index) => setState(() => _selected = index),
          ),
        ],
        const SizedBox(height: AppTokens.s5),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Metric(
              value: StatsFormat.compactCount(insights.plays),
              unit: l10n.statsPlaysUnit(insights.plays),
            ),
            _Metric(
              value: StatsFormat.compactCount(insights.skips),
              unit: l10n.statsSkipsUnit(insights.skips),
            ),
            _Metric(
              value: StatsFormat.compactCount(insights.uniqueSongs),
              unit: l10n.statsSongsUnit(insights.uniqueSongs),
            ),
            _Metric(
              value: l10n.statsStreakDays(insights.currentStreak),
              unit: l10n.statsStreakUnit,
            ),
          ],
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  final String value;
  final String unit;

  const _Metric({required this.value, required this.unit});

  @override
  Widget build(BuildContext context) => Expanded(
        child: MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value, style: AppTokens.stat(context)),
              ),
              Text(
                unit,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTokens.rowSubtitle(context),
              ),
            ],
          ),
        ),
      );
}
