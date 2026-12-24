import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/models/search_filter.dart';
import '../domain/models/search_result.dart';
import '../domain/services/search_service.dart';
import '../domain/services/search_taste.dart';
import '../domain/services/song_affinity.dart';
import '../domain/services/taste_model.dart';
import '../models/song.dart';
import 'providers.dart';

/// Provider for the search service
final searchServiceProvider = Provider<SearchService>((ref) {
  return SearchService();
});

/// Provider for the search filter state using Notifier
final searchFilterProvider =
    NotifierProvider<SearchFilterNotifier, SearchFilterState>(() {
  return SearchFilterNotifier();
});

/// Notifier for managing search filter state
class SearchFilterNotifier extends Notifier<SearchFilterState> {
  @override
  SearchFilterState build() {
    return const SearchFilterState(all: true);
  }

  /// Toggles a filter type
  void toggleFilter(SearchFilterType type) {
    state = state.toggleFilter(type);
  }

  /// Selects a specific filter
  void selectFilter(SearchFilterType type) {
    state = state.selectFilter(type);
  }
}

/// Listening history in the shape the search ranker consumes.
///
/// Both channels already exist for shuffle and the library's Recommended sort,
/// so search adds two map lookups per comparison rather than a second model.
/// This provider is rebuilt per history change, never per keystroke: the artist
/// channel carries the smart model's recency weighting, so an artist this device
/// still plays leads, and one it played heavily months ago does not.
final searchTasteProvider = FutureProvider<SearchTaste>((ref) async {
  Map<String, SongAffinity> affinities = const {};
  try {
    affinities = await ref.watch(songAffinitiesProvider.future);
  } on Object catch (_) {
    // A missing affinity map means unranked by taste, not a broken search.
  }

  TasteSnapshot? snapshot;
  try {
    snapshot = await ref.watch(tasteSnapshotProvider.future);
  } on Object catch (_) {
    snapshot = null;
  }

  final songs = <String, double>{
    for (final entry in affinities.entries) entry.key: entry.value.affinity,
  };

  final rawArtists = <String, double>{};
  if (snapshot != null) {
    for (final entry in snapshot.artists.entries) {
      // Trend leads; the long run is a mild tailwind, so months-old listening
      // cannot outrank this month's.
      final mass = entry.value.trendMass + entry.value.longMass * 0.3;
      if (mass > 0) rawArtists[entry.key] = mass;
    }
  }
  if (rawArtists.isEmpty) return SearchTaste(songs: songs);

  final strongest = rawArtists.values.reduce(math.max);
  return SearchTaste(
    songs: songs,
    artists: {
      for (final entry in rawArtists.entries)
        entry.key: entry.value / strongest,
    },
  );
});

/// Streamed tracks saved to the library. Only that set matters to a search: a
/// favourite or a play count changing must not re-run it.
final _savedRemoteSongsProvider = Provider<List<Song>>((ref) {
  ref.watch(userDataProvider.select((data) => [
        for (final song in data.remoteSongs.values)
          if (data.isInRemoteLibrary(song.filename)) song.filename,
      ].join('\u0000')));
  final userData = ref.read(userDataProvider);
  return [
    for (final song in userData.remoteSongs.values)
      if (userData.isInRemoteLibrary(song.filename)) song,
  ];
});

/// Everything a search looks through. Held as one list between keystrokes: the
/// native core keeps its copy for as long as it is handed the same one.
final _searchableSongsProvider = Provider<List<Song>>((ref) => [
      ...?ref.watch(songsProvider).value,
      ...ref.watch(_savedRemoteSongsProvider),
    ]);

/// Provider for search results. Auto-disposed so each keystroke's query does
/// not stay cached; the screen keeps the last answer on screen while the next
/// one runs.
final searchResultsProvider = FutureProvider.autoDispose
    .family<List<SearchResult>, String>((ref, query) async {
  final filterState = ref.watch(searchFilterProvider);

  if (query.isEmpty) {
    return const [];
  }

  await ref.watch(songsProvider.future);
  // A streamed track counts as a library row once it is saved, so its title,
  // artist and the lyrics the player cached for it are searchable too.
  final remote = ref.watch(_savedRemoteSongsProvider);
  final searchable = ref.watch(_searchableSongsProvider);

  final searchService = ref.read(searchServiceProvider);
  await searchService.syncRemoteLibrary(remote);
  final taste = await ref.watch(searchTasteProvider.future);

  return searchService.search(
    query: query,
    filterState: filterState,
    allSongs: searchable,
    taste: taste,
  );
});
