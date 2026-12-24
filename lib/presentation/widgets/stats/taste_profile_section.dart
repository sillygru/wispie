import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/models/taste_profile.dart';
import '../../../l10n/l10n.dart';
import '../../tokens/app_tokens.dart';
import '../../utils/stats_format.dart';
import 'ranked_row.dart';
import 'stats_heading.dart';

/// What Smart Shuffle has learned: the artists it leans on, songs the listener
/// is warming to or tiring of, deliberate picks, and genres.
class TasteProfileSection extends StatelessWidget {
  final TasteProfile? profile;
  final Color accent;

  const TasteProfileSection({
    super.key,
    required this.profile,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final profile = this.profile;
    final bool learning = profile == null || profile.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatsHeading(l10n.statsSectionTasteProfile),
        Text(
          learning ? l10n.statsTasteLearning : l10n.statsTasteProfileNote,
          style: AppTokens.rowSubtitle(context),
        ),
        if (!learning) ...[
          if (profile.artists.isNotEmpty) ...[
            StatsSubheading(l10n.statsTasteArtists),
            for (final artist in profile.artists.take(_rows))
              RankedRow(
                name: artist.name,
                detail: _artistDetail(context, artist),
                value: StatsFormat.percent(artist.share),
                share: artist.mass / _top(profile.artists.map((a) => a.mass)),
                accent: accent,
                leading: RankedArtwork.artist(artist.name),
              ),
          ],
          ..._songs(l10n, l10n.statsTasteRising, profile.rising),
          ..._songs(l10n, l10n.statsTasteCooling, profile.cooling),
          ..._songs(l10n, l10n.statsTastePicks, profile.picks),
          if (profile.genres.isNotEmpty) ...[
            StatsSubheading(l10n.statsTasteGenres),
            for (final genre in profile.genres.take(_rows))
              RankedRow(
                name: genre.key,
                value: StatsFormat.percent(genre.value),
                share: genre.value / _top(profile.genres.map((g) => g.value)),
                accent: accent,
              ),
          ],
        ],
      ],
    );
  }

  static const int _rows = 5;

  static double _top(Iterable<double> values) {
    final double top = values.reduce(math.max);
    return top <= 0 ? 1 : top;
  }

  List<Widget> _songs(
    AppLocalizations l10n,
    String label,
    List<TasteSong> songs,
  ) =>
      [
        if (songs.isNotEmpty) StatsSubheading(label),
        for (final song in songs.take(_rows))
          RankedRow(
            name: song.title,
            detail: song.artist,
            value: l10n.statsPlaysCount(song.plays),
            accent: accent,
            leading: RankedArtwork.song(
              coverUrl: song.coverUrl,
              filename: song.filename,
            ),
          ),
      ];

  /// Empty rather than null, so a steady artist does not fall back to a
  /// play count the profile does not measure.
  String _artistDetail(BuildContext context, TasteArtist artist) {
    final l10n = context.l10n;
    final parts = [
      switch (artist.trend) {
        TasteTrend.rising => l10n.statsTasteTrendRising,
        TasteTrend.cooling => l10n.statsTasteTrendCooling,
        TasteTrend.steady => null,
      },
      switch (artist.peak) {
        TasteDaypart.night => l10n.statsTastePeakNight,
        TasteDaypart.morning => l10n.statsTastePeakMorning,
        TasteDaypart.afternoon => l10n.statsTastePeakAfternoon,
        TasteDaypart.evening => l10n.statsTastePeakEvening,
        null => null,
      },
    ].nonNulls;
    return parts.join(' · ');
  }
}
