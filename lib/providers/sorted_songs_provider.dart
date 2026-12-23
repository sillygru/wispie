import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../services/library_logic.dart';
import 'providers.dart';
import 'track_positions_provider.dart';

/// The library in a given order, sorted off the UI thread.
///
/// Carries the list it sorted so a screen can tell a fresh answer from one that
/// belongs to the library as it was before a scan.
final sortedSongsProvider = FutureProvider.autoDispose
    .family<({List<Song> source, List<Song> sorted}), SongSortOrder>(
  (ref, order) async {
    final songs = ref.watch(songsProvider).value ?? const <Song>[];
    ref.watch(trackPositionsProvider);
    final recommended = order == SongSortOrder.recommended;
    final sorted = await LibraryLogic.sortSongsInBackground(
      songs,
      order,
      userData: recommended ? ref.watch(userDataProvider) : null,
      shuffleConfig: recommended
          ? ref
              .watch(audioPlayerManagerProvider)
              .shuffleStateNotifier
              .value
              .config
          : null,
      lastPlayedTimestamps: order == SongSortOrder.recentlyPlayed
          ? ref.watch(lastPlayedTimestampsProvider).value
          : null,
      affinities: recommended ? ref.watch(songAffinitiesProvider).value : null,
      tasteSnapshot:
          recommended ? ref.watch(tasteSnapshotProvider).value : null,
    );
    return (source: songs, sorted: sorted);
  },
);
