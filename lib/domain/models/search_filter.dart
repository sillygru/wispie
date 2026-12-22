import 'package:equatable/equatable.dart';

/// Enum representing the different types of search filters
enum SearchFilterType {
  all,
  songs,
  artists,
  albums,
  lyrics,
}

/// Model representing the state of search filters
///
/// The filter logic follows these rules:
/// - Selecting "All" deselects all specific filters
/// - Selecting any specific filter deselects "All"
/// - Multiple specific filters can be selected simultaneously
class SearchFilterState extends Equatable {
  final bool all;
  final bool songs;
  final bool artists;
  final bool albums;
  final bool lyrics;

  const SearchFilterState({
    this.all = true,
    this.songs = false,
    this.artists = false,
    this.albums = false,
    this.lyrics = false,
  });

  /// Toggles a specific filter type
  /// Handles the mutual exclusivity between "All" and specific filters
  SearchFilterState toggleFilter(SearchFilterType type) {
    switch (type) {
      case SearchFilterType.all:
        // Selecting "All" clears all specific filters
        return const SearchFilterState(all: true);
      case SearchFilterType.songs:
        return _toggleSpecificFilter(songs: !songs);
      case SearchFilterType.artists:
        return _toggleSpecificFilter(artists: !artists);
      case SearchFilterType.albums:
        return _toggleSpecificFilter(albums: !albums);
      case SearchFilterType.lyrics:
        return _toggleSpecificFilter(lyrics: !lyrics);
    }
  }

  /// Helper to toggle a specific filter and clear "All"
  SearchFilterState _toggleSpecificFilter({
    bool? songs,
    bool? artists,
    bool? albums,
    bool? lyrics,
  }) {
    return SearchFilterState(
      all: false,
      songs: songs ?? this.songs,
      artists: artists ?? this.artists,
      albums: albums ?? this.albums,
      lyrics: lyrics ?? this.lyrics,
    );
  }

  /// Sets a specific filter to selected state (for UI chip selection)
  SearchFilterState selectFilter(SearchFilterType type) {
    switch (type) {
      case SearchFilterType.all:
        return const SearchFilterState(all: true);
      case SearchFilterType.songs:
        return SearchFilterState(
          all: false,
          songs: true,
          artists: artists,
          albums: albums,
          lyrics: lyrics,
        );
      case SearchFilterType.artists:
        return SearchFilterState(
          all: false,
          songs: songs,
          artists: true,
          albums: albums,
          lyrics: lyrics,
        );
      case SearchFilterType.albums:
        return SearchFilterState(
          all: false,
          songs: songs,
          artists: artists,
          albums: true,
          lyrics: lyrics,
        );
      case SearchFilterType.lyrics:
        return SearchFilterState(
          all: false,
          songs: songs,
          artists: artists,
          albums: albums,
          lyrics: true,
        );
    }
  }

  @override
  List<Object?> get props => [
        all,
        songs,
        artists,
        albums,
        lyrics,
      ];

  @override
  String toString() {
    return 'SearchFilterState(all: $all, songs: $songs, artists: $artists, albums: $albums, lyrics: $lyrics)';
  }
}
