import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/listening_insights.dart';
import '../../../domain/models/play_source.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/insights_provider.dart';
import '../../../providers/providers.dart';
import '../../components/app_icon.dart';
import '../../components/app_section_header.dart';
import '../../components/cover_mosaic.dart';
import '../../components/pressable.dart';
import '../../routes/app_page_route.dart';
import '../../screens/stats_screen.dart';
import '../../tokens/app_icons.dart';
import '../../tokens/app_tokens.dart';
import '../../utils/stats_format.dart';
import '../album_art_image.dart';

/// Listening at a glance: how long, on which days, and the songs behind it.
/// Shares its window with the stats screen, which opens on tap.
class ListeningGlance extends ConsumerWidget {
  const ListeningGlance({super.key});

  static const int _coverCount = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final range = ref.watch(statsRangeProvider);
    final insights = ref.watch(listeningInsightsProvider);
    final ListeningInsights? data = insights.value;
    final bool hasData = data != null && !data.isEmpty;

    final songs = ref.watch(songsByFilenameProvider);
    final covers = [
      if (hasData)
        for (final ranked in data.topSongs)
          if (songs[ranked.filename] case final song?) song,
    ].take(_coverCount).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Pressable(
          onTap: () => context.pushApp(const StatsScreen()),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.gutter),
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
                        style: AppTokens.paneTitle(context),
                      ),
                    ),
                    const AppIcon(
                      AppIcons.chevronRight,
                      size: AppTokens.iconMd,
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
                  _Bars(points: data.trend),
                ],
              ],
            ),
          ),
        ),
        if (covers.isNotEmpty) ...[
          AppSectionHeader(label: l10n.profileTopSongs, large: true),
          CoverMosaic(
            featured: true,
            items: [
              for (final song in covers)
                MosaicItem(
                  title: song.title,
                  artwork: (width, height) => AlbumArtImage(
                    url: song.coverUrl ?? '',
                    filename: song.filename,
                    width: width,
                    height: height,
                    fit: BoxFit.cover,
                    memCacheWidth:
                        (width * MediaQuery.devicePixelRatioOf(context))
                            .round(),
                  ),
                  onTap: () => ref.read(audioPlayerManagerProvider).playSong(
                        song,
                        contextQueue: covers,
                        origin: PlayOrigin.home,
                      ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// One bar per day, the busiest in the accent. Days without music keep a stub
/// so the row still reads as a calendar.
class _Bars extends StatelessWidget {
  final List<TrendPoint> points;

  const _Bars({required this.points});

  static const double _height = 96;
  static const double _stub = 3;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();
    var peak = 0;
    for (var i = 1; i < points.length; i++) {
      if (points[i].listened > points[peak].listened) peak = i;
    }
    final int top = points[peak].listened.inSeconds;
    final Color accent = Theme.of(context).colorScheme.primary;

    return Column(
      children: [
        SizedBox(
          height: _height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < points.length; i++)
                Expanded(
                  child: Container(
                    height: top == 0
                        ? _stub
                        : _stub +
                            (_height - _stub) *
                                points[i].listened.inSeconds /
                                top,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: points[i].plays == 0
                          ? AppTokens.surface(2)
                          : i == peak
                              ? accent
                              : AppTokens.fgSecondary,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(3),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppTokens.s1),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(points.first.caption, style: AppTokens.axisLabel(context)),
            Text(points.last.caption, style: AppTokens.axisLabel(context)),
          ],
        ),
      ],
    );
  }
}
