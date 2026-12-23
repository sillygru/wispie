import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import 'providers.dart';

/// An album with the moment any of its songs last played.
typedef RecentAlbum = ({String name, List<Song> songs, DateTime playedAt});

/// Albums by how recently they were played: the last seven days, then the
/// thirty before those. Newest first.
typedef RecentAlbums = ({List<RecentAlbum> week, List<RecentAlbum> earlier});

final recentAlbumsProvider = Provider<RecentAlbums>((ref) {
  const RecentAlbums none = (week: [], earlier: []);
  final played = ref.watch(lastPlayedTimestampsProvider).value;
  if (played == null || played.isEmpty) return none;

  final now = DateTime.now();
  final weekStart = now.subtract(const Duration(days: 7));
  final earlierStart = weekStart.subtract(const Duration(days: 30));
  final week = <RecentAlbum>[];
  final earlier = <RecentAlbum>[];

  for (final MapEntry(key: name, value: songs)
      in ref.watch(albumMapProvider).entries) {
    // Untagged files share one nameless group, which is not an album.
    if (name.trim().isEmpty || songs.isEmpty) continue;
    double latest = 0;
    for (final song in songs) {
      final at = played[song.filename] ?? 0;
      if (at > latest) latest = at;
    }
    if (latest <= 0) continue;
    final playedAt =
        DateTime.fromMillisecondsSinceEpoch((latest * 1000).round());
    if (playedAt.isBefore(earlierStart)) continue;
    (playedAt.isBefore(weekStart) ? earlier : week)
        .add((name: name, songs: songs, playedAt: playedAt));
  }

  int newestFirst(RecentAlbum a, RecentAlbum b) =>
      b.playedAt.compareTo(a.playedAt);
  return (
    week: week..sort(newestFirst),
    earlier: earlier..sort(newestFirst),
  );
});
