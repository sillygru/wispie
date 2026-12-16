import 'package:flutter/material.dart';

import '../../../domain/models/listening_insights.dart';
import '../../../domain/models/taste_profile.dart';
import '../../../l10n/l10n.dart';
import '../../components/app_surface.dart';
import '../../tokens/app_tokens.dart';
import '../../utils/stats_format.dart';
import '../album_art_image.dart';
import 'ranked_row.dart';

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
    final note = Padding(
      padding: const EdgeInsets.only(left: AppTokens.s1, bottom: AppTokens.s3),
      child: Text(
        profile == null || profile.isEmpty
            ? l10n.statsTasteLearning
            : l10n.statsTasteProfileNote,
        style: AppTokens.meta(context),
      ),
    );
    if (profile == null || profile.isEmpty) return note;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        note,
        ..._block(
          context,
          label: l10n.statsTasteArtists,
          rows: {
            for (final artist in profile.artists)
              RankedName(
                name: artist.name,
                detail: _artistDetail(context, artist),
                plays: 0,
                listened: Duration.zero,
              ): (artist.mass, StatsFormat.percent(artist.share)),
          },
          first: true,
        ),
        ..._songBlock(context, l10n.statsTasteRising, profile.rising),
        ..._songBlock(context, l10n.statsTasteCooling, profile.cooling),
        ..._songBlock(context, l10n.statsTastePicks, profile.picks),
        ..._block(
          context,
          label: l10n.statsTasteGenres,
          rows: {
            for (final genre in profile.genres)
              RankedName(
                name: genre.key,
                detail: '',
                plays: 0,
                listened: Duration.zero,
              ): (genre.value, StatsFormat.percent(genre.value)),
          },
        ),
      ],
    );
  }

  List<Widget> _songBlock(
    BuildContext context,
    String label,
    List<TasteSong> songs,
  ) =>
      _block(
        context,
        label: label,
        rows: {
          for (final song in songs)
            RankedName(
              name: song.title,
              detail: song.artist,
              filename: song.filename,
              coverUrl: song.coverUrl,
              plays: song.plays,
              listened: Duration.zero,
            ): (song.weight, '${song.plays}'),
        },
        artwork: true,
      );

  /// One labelled ranked list. [rows] maps each row to its bar weight and the
  /// figure on its right.
  List<Widget> _block(
    BuildContext context, {
    required String label,
    required Map<RankedName, (double, String)> rows,
    bool artwork = false,
    bool first = false,
  }) {
    if (rows.isEmpty) return const [];
    return [
      if (!first) const SizedBox(height: AppTokens.s4),
      Padding(
        padding:
            const EdgeInsets.only(left: AppTokens.s1, bottom: AppTokens.s2),
        child: Text(label, style: AppTokens.sectionLabel(context)),
      ),
      AppSurface(
        clipContent: true,
        padding: const EdgeInsets.all(AppTokens.s2),
        child: RankedGroup(
          entries: rows.keys.toList(growable: false),
          accent: accent,
          weightOf: (entry) => rows[entry]!.$1,
          trailingOf: (entry) => rows[entry]!.$2,
          leadingBuilder: artwork
              ? (entry, _) => RankedArtwork(
                    child: AlbumArtImage(
                      url: entry.coverUrl ?? '',
                      filename: entry.filename,
                      width: RankedArtwork.size,
                      height: RankedArtwork.size,
                      fit: BoxFit.cover,
                      memCacheWidth: (RankedArtwork.size * 4).toInt(),
                      memCacheHeight: (RankedArtwork.size * 4).toInt(),
                    ),
                  )
              : null,
        ),
      ),
    ];
  }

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
