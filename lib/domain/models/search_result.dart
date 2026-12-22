import 'package:equatable/equatable.dart';
import '../../models/song.dart';
import 'search_filter.dart';

/// Represents a match found in lyrics with the matched text
class LyricsMatch extends Equatable {
  final String matchedText;
  final String fullLine;
  final Duration? timestamp;

  const LyricsMatch({
    required this.matchedText,
    required this.fullLine,
    this.timestamp,
  });

  @override
  List<Object?> get props => [matchedText, fullLine, timestamp];
}

/// Represents a search result with optional lyrics match information
class SearchResult extends Equatable {
  final Song song;
  final LyricsMatch? lyricsMatch;
  final Set<SearchFilterType> matchedFilters;

  const SearchResult({
    required this.song,
    this.lyricsMatch,
    required this.matchedFilters,
  });

  /// Returns true if this result matched through lyrics
  bool get hasLyricsMatch => lyricsMatch != null;

  /// Returns true if this result matched through song title
  bool get matchedTitle => matchedFilters.contains(SearchFilterType.songs);

  /// Returns true if this result matched through artist name
  bool get matchedArtist => matchedFilters.contains(SearchFilterType.artists);

  /// Returns true if this result matched through album name
  bool get matchedAlbum => matchedFilters.contains(SearchFilterType.albums);

  @override
  List<Object?> get props => [song, lyricsMatch, matchedFilters];
}
