import 'metadata_field.dart';

class OnlineSearchResult {
  final String title;
  final String artist;
  final String album;
  final String? coverUrl;
  final String source; // 'deezer' or 'itunes'
  final Duration? duration;
  final Map<MetadataField, String> extra;

  const OnlineSearchResult({
    required this.title,
    required this.artist,
    required this.album,
    this.coverUrl,
    required this.source,
    this.duration,
    this.extra = const {},
  });

  @override
  String toString() {
    return 'OnlineSearchResult(title: $title, artist: $artist, album: $album, source: $source)';
  }
}
