import 'package:flutter/material.dart';

import '../../../domain/models/listening_insights.dart';
import '../../../l10n/l10n.dart';
import '../../utils/stats_format.dart';
import 'ranked_row.dart';
import 'stats_heading.dart';

/// The most-played artists, songs and albums in the window.
class TopListsSection extends StatelessWidget {
  final ListeningInsights insights;
  final Color accent;

  const TopListsSection({
    super.key,
    required this.insights,
    required this.accent,
  });

  static const int _rows = 5;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._byTime(
          l10n,
          l10n.statsTopArtists,
          insights.topArtists,
          (entry) => RankedArtwork.artist(entry.name),
        ),
        if (insights.topSongs.isNotEmpty) StatsHeading(l10n.statsTopTracks),
        for (final (i, song) in insights.topSongs.take(_rows).indexed)
          RankedRow(
            rank: i + 1,
            name: song.name,
            detail: song.detail,
            value: l10n.statsPlaysCount(song.plays),
            accent: accent,
            leading: RankedArtwork.song(
              coverUrl: song.coverUrl,
              filename: song.filename,
            ),
          ),
        ..._byTime(
          l10n,
          l10n.statsTopAlbums,
          insights.topAlbums,
          (entry) => RankedArtwork.album(entry.name, artist: entry.detail),
        ),
      ],
    );
  }

  List<Widget> _byTime(
    AppLocalizations l10n,
    String title,
    List<RankedName> entries,
    Widget Function(RankedName entry) artwork,
  ) {
    if (entries.isEmpty) return const [];
    // They come ranked by plays, while the bars show time.
    final longest = [...entries]
      ..sort((a, b) => b.listened.compareTo(a.listened));
    final int top = longest.first.listened.inMilliseconds;
    return [
      StatsHeading(title),
      for (final entry in longest.take(_rows))
        RankedRow(
          name: entry.name,
          value: StatsFormat.duration(entry.listened, l10n),
          share: top == 0 ? 0 : entry.listened.inMilliseconds / top,
          accent: accent,
          leading: artwork(entry),
        ),
    ];
  }
}
