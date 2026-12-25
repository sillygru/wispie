import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/listening_insights.dart';
import '../../../domain/models/play_source.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/insights_provider.dart';
import '../../../providers/providers.dart';
import '../../components/app_icon.dart';
import '../../components/app_section_header.dart';
import '../../routes/app_page_route.dart';
import '../../screens/stats_screen.dart';
import '../../tokens/app_icons.dart';
import '../../tokens/app_tokens.dart';
import '../../utils/stats_format.dart';
import '../../components/app_surface.dart';
import '../song_list_item.dart';
import 'bar_series_chart.dart';

/// Listening at a glance: how long, on which days, and the songs behind it.
/// Shares its window with the stats screen, which opens on tap.
class ListeningGlance extends ConsumerWidget {
  const ListeningGlance({super.key});

  static const int _songCount = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final range = ref.watch(statsRangeProvider);
    final insights = ref.watch(listeningInsightsProvider);
    final ListeningInsights? data = insights.value;
    final bool hasData = data != null && !data.isEmpty;

    final songs = ref.watch(songsByFilenameProvider);
    final top = [
      if (hasData)
        for (final ranked in data.topSongs)
          if (songs[ranked.filename] case final song?) song,
    ].take(_songCount).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.gutter),
          child: AppSurface(
            padding: const EdgeInsets.all(AppTokens.gutter),
            onTap: () => context.pushApp(const StatsScreen()),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        // The window is shared, so name the one in use.
                        range == StatsRange.month
                            ? l10n.profileThisMonth
                            : range.title,
                        style: AppTokens.rowSubtitle(context),
                      ),
                    ),
                    const AppIcon(
                      AppIcons.chevronRight,
                      size: AppTokens.iconSm,
                      color: AppTokens.fgTertiary,
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.s1),
                Text(
                  hasData ? StatsFormat.duration(data.listened, l10n) : '-',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.display(context),
                ),
                const SizedBox(height: AppTokens.s1),
                Text(
                  switch (insights) {
                    AsyncError() => l10n.statsLoadError,
                    _ when data == null => l10n.statsReadingHistory,
                    _ when data.isEmpty => l10n.statsEmptyHint,
                    _ => l10n.statsPlaysCount(data.plays),
                  },
                  style: AppTokens.rowSubtitle(context),
                ),
                if (hasData) ...[
                  const SizedBox(height: AppTokens.s4),
                  _Bars(insights: data),
                ],
              ],
            ),
          ),
        ),
        if (top.isNotEmpty) ...[
          AppSectionHeader(label: l10n.profileTopSongs, large: true),
          for (final song in top)
            SongListItem(
              key: ValueKey('you_${song.filename}'),
              song: song,
              heroTagPrefix: 'you',
              selectionScope: top,
              onTap: () => ref.read(audioPlayerManagerProvider).playSong(
                    song,
                    contextQueue: top,
                    origin: PlayOrigin.home,
                  ),
            ),
        ],
      ],
    );
  }
}

/// One bar per day, the busiest in pink. Days without music keep a stub so the
/// row still reads as a calendar.
class _Bars extends StatelessWidget {
  final ListeningInsights insights;

  const _Bars({required this.insights});

  @override
  Widget build(BuildContext context) {
    final points = StatsFormat.recordedTrend(insights);
    if (points.isEmpty) return const SizedBox.shrink();
    final TrendPoint? peak = insights.peakTrendPoint;
    final ticks = StatsFormat.trendTicks(insights, points, context.l10n);
    return IgnorePointer(
      child: BarSeriesChart(
        values: [
          for (final point in points) point.listened.inMilliseconds.toDouble(),
        ],
        labels: [
          for (final (i, tick) in ticks.indexed)
            i == 0 || i == ticks.length - 1 ? tick : '',
        ],
        peakIndex: peak == null ? null : points.indexOf(peak),
        accent: AppTokens.fgPrimary,
        height: AppTokens.chartHeightSmall,
        onSelect: (_) {},
      ),
    );
  }
}
