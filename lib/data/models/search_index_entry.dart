import 'package:equatable/equatable.dart';

/// Index metadata for monitoring and optimization
class SearchIndexStats extends Equatable {
  final int totalEntries;
  final int entriesWithLyrics;
  final int totalLyricsChars;
  final DateTime? lastUpdated;

  const SearchIndexStats({
    required this.totalEntries,
    required this.entriesWithLyrics,
    required this.totalLyricsChars,
    this.lastUpdated,
  });

  factory SearchIndexStats.empty() {
    return const SearchIndexStats(
      totalEntries: 0,
      entriesWithLyrics: 0,
      totalLyricsChars: 0,
      lastUpdated: null,
    );
  }

  @override
  List<Object?> get props => [
        totalEntries,
        entriesWithLyrics,
        totalLyricsChars,
        lastUpdated,
      ];
}
