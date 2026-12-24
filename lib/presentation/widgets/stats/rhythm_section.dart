import 'package:flutter/material.dart';

import '../../../domain/models/listening_insights.dart';
import '../../../l10n/l10n.dart';
import '../../utils/stats_format.dart';
import 'bar_series_chart.dart';
import 'stats_heading.dart';

/// When listening happens: by hour of the day and by day of the week.
///
/// Both charts show time heard rather than play counts, because a skipped tap
/// and a finished song would weigh the same as plays.
class RhythmSection extends StatelessWidget {
  final ListeningInsights insights;
  final Color accent;

  const RhythmSection({
    super.key,
    required this.insights,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Histogram(
          title: l10n.statsByHour,
          buckets: insights.byHour,
          peak: insights.peakHour,
          accent: accent,
          name: StatsFormat.hour,
          summary: (hour) => l10n.statsMostlyAround(StatsFormat.hour(hour)),
          tick: (hour) =>
              hour % 6 == 0 || hour == 23 ? StatsFormat.hour(hour) : '',
        ),
        _Histogram(
          title: l10n.statsByWeekday,
          buckets: insights.byWeekday,
          peak: insights.peakWeekday,
          accent: accent,
          name: weekdayName,
          summary: (day) => l10n.statsMostlyOn(weekdayName(day)),
          tick: StatsFormat.weekday,
        ),
      ],
    );
  }
}

class _Histogram extends StatefulWidget {
  final String title;
  final List<HistogramBucket> buckets;
  final int? peak;
  final Color accent;
  final String Function(int index) name;
  final String Function(int index) summary;
  final String Function(int index) tick;

  const _Histogram({
    required this.title,
    required this.buckets,
    required this.peak,
    required this.accent,
    required this.name,
    required this.summary,
    required this.tick,
  });

  @override
  State<_Histogram> createState() => _HistogramState();
}

class _HistogramState extends State<_Histogram> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final int? selected = _selected;
    final int? peak = widget.peak;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatsHeading(
          widget.title,
          readout: selected != null
              ? l10n.statsReadout(
                  widget.name(selected),
                  StatsFormat.duration(widget.buckets[selected].listened, l10n),
                )
              : peak == null
                  ? l10n.statsNoListening
                  : widget.summary(peak),
        ),
        BarSeriesChart(
          values: [
            for (final bucket in widget.buckets)
              bucket.listened.inMilliseconds.toDouble(),
          ],
          labels: [
            for (var i = 0; i < widget.buckets.length; i++) widget.tick(i),
          ],
          peakIndex: peak,
          selectedIndex: selected,
          accent: widget.accent,
          onSelect: (index) => setState(() => _selected = index),
        ),
      ],
    );
  }
}
