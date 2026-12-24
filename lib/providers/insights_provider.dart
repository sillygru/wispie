import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/insights_repository.dart';
import '../domain/models/listening_insights.dart';
import '../domain/models/taste_profile.dart';
import '../domain/services/insights_builder.dart';
import '../domain/services/taste_model.dart';
import '../models/song.dart';
import 'providers.dart';

/// Which window the stats screen is showing.
///
/// UI state, not persisted state — it lives for as long as the screen does and
/// defaults to a month, which is the window that answers "how have I been
/// listening lately" without drowning in a decade of history.
class StatsRangeNotifier extends Notifier<StatsRange> {
  @override
  StatsRange build() => StatsRange.month;

  void select(StatsRange range) {
    if (range == state) return;
    state = range;
  }
}

final statsRangeProvider =
    NotifierProvider<StatsRangeNotifier, StatsRange>(StatsRangeNotifier.new);

final insightsRepositoryProvider = Provider<InsightsRepository>(
  (_) => InsightsRepository(),
);

/// Folded off the UI thread: it reads the whole play log at once. A function of
/// its own, so nothing but its arguments is sent across.
Future<ListeningInsights> _foldInsights({
  required List<PlayEventSample> events,
  required Map<String, Song> library,
  required Set<String> favorites,
  required StatsRange range,
  required DateTime now,
}) =>
    Isolate.run(
      () => buildInsights(
        events: events,
        library: library,
        favorites: favorites,
        range: range,
        now: now,
      ),
    );

/// The whole stats screen's data, folded for the selected range.
///
/// Watching [statsRangeProvider] here rather than in the screen is what makes
/// switching ranges recompute instead of showing the previous window's
/// numbers under the new chip.
final listeningInsightsProvider =
    FutureProvider<ListeningInsights>((ref) async {
  final range = ref.watch(statsRangeProvider);
  final library = await ref.watch(songsProvider.future);
  final remoteSongs = ref.watch(userDataProvider.select((s) => s.remoteSongs));
  final favorites = ref.watch(userDataProvider.select((s) => s.favorites));
  final repository = ref.watch(insightsRepositoryProvider);

  final events = await repository.loadPlayEvents();
  return _foldInsights(
    events: events,
    // Streamed tracks (YouTube) are played from the same play log, so
    // leaving them out of the lookup would silently drop their plays from every
    // leaderboard on this screen.
    library: {
      for (final song in library) song.filename: song,
      ...remoteSongs,
    },
    favorites: favorites.toSet(),
    range: range,
    now: DateTime.now(),
  );
});

/// The song whose cover stands for an album or an artist in the listening
/// lists: the one of theirs played most.
final rankedCoversProvider = Provider.autoDispose<
    ({Map<(String, String), Song> albums, Map<String, Song> artists})>((ref) {
  final albums = <(String, String), Song>{};
  final artists = <String, Song>{};
  Song better(Song song, Song? held) =>
      held == null || song.playCount > held.playCount ? song : held;
  for (final song in ref.watch(songsByFilenameProvider).values) {
    if (song.coverUrl?.isEmpty ?? true) continue;
    final album = (song.album, song.artist);
    albums[album] = better(song, albums[album]);
    artists[song.artist] = better(song, artists[song.artist]);
  }
  return (albums: albums, artists: artists);
});

/// Smart Shuffle's learned taste, for the stats screen. Covers all history,
/// not the selected range, because that is what the shuffle itself reads.
final tasteProfileProvider = FutureProvider<TasteProfile?>((ref) async {
  final snapshot = await ref.watch(tasteSnapshotProvider.future);
  if (snapshot == null) return null;
  final library = await ref.watch(songsProvider.future);
  final remoteSongs = ref.watch(userDataProvider.select((s) => s.remoteSongs));
  final songs = <String, Song>{
    for (final song in library) song.filename: song,
    ...remoteSongs,
  };
  final played = [
    for (final filename in snapshot.songs.keys)
      if (songs[filename] case final song?) song,
  ];
  final keys = tasteArtistKeys([
    for (final song in played) (artist: song.artist, filename: song.filename),
  ]);
  final artistKeys = <String, String>{};
  for (final (index, key) in keys.indexed) {
    final name = played[index].artist.trim();
    if (name.isNotEmpty) artistKeys.putIfAbsent(key, () => name);
  }
  return TasteProfile.from(snapshot, songs: songs, artistKeys: artistKeys);
});
