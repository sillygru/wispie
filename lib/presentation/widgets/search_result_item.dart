import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/search_result.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/artist_album_art_provider.dart';
import '../components/app_icon.dart';
import '../components/app_list_row.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import 'collection_cover.dart';
import 'lyrics_match_widget.dart';
import 'song_list_item.dart';

/// A song hit in search. Same anatomy as a library row, with the matched part
/// of the title and byline emphasised and the song menu on the right.
class SearchResultItem extends ConsumerWidget {
  final SearchResult result;
  final String searchQuery;
  final VoidCallback onTap;

  /// The visible song hits, for select all and range selection.
  final List<Song>? selectionScope;

  const SearchResultItem({
    super.key,
    required this.result,
    required this.searchQuery,
    required this.onTap,
    this.selectionScope,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = result.song;
    const emphasis = TextStyle(fontWeight: FontWeight.w800);
    final album = song.album.trim();
    final bool albumHit = album.isNotEmpty &&
        highlightMatches(album, searchQuery, emphasis)
            .any((span) => span.style != null);

    return SongListItem(
      song: song,
      heroTagPrefix: 'search',
      selectionScope: selectionScope,
      onTap: onTap,
      titleWidget: Text.rich(
        TextSpan(
          children: highlightMatches(song.title, searchQuery, emphasis),
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTokens.rowTitle(context),
      ),
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(
              children: highlightMatches(
                albumHit ? '${song.artist}, $album' : song.artist,
                searchQuery,
                emphasis,
              ),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (result.hasLyricsMatch)
            LyricsMatchWidget(
              lyricsMatch: result.lyricsMatch!,
              searchQuery: searchQuery,
            ),
        ],
      ),
    );
  }
}

/// Splits [text] into spans with every occurrence of each query word
/// emphasised, so a multi-word or out-of-order query still shows what hit.
List<TextSpan> highlightMatches(String text, String query, TextStyle emphasis) {
  final tokens = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty || text.isEmpty) return [TextSpan(text: text)];

  final lower = text.toLowerCase();
  // Lowercasing can change length for a few scripts; skip emphasis then
  // rather than slice at the wrong offsets.
  if (lower.length != text.length) return [TextSpan(text: text)];

  final marked = List<bool>.filled(text.length, false);
  for (final token in tokens) {
    var from = lower.indexOf(token);
    while (from >= 0) {
      for (var i = from; i < from + token.length; i++) {
        marked[i] = true;
      }
      from = lower.indexOf(token, from + token.length);
    }
  }

  final spans = <TextSpan>[];
  var start = 0;
  for (var i = 1; i <= text.length; i++) {
    if (i == text.length || marked[i] != marked[start]) {
      final piece = text.substring(start, i);
      spans.add(marked[start]
          ? TextSpan(text: piece, style: emphasis)
          : TextSpan(text: piece));
      start = i;
    }
  }
  return spans;
}

/// An artist hit in search.
class ArtistSearchResultItem extends ConsumerWidget {
  final String artistName;
  final List<Song> songs;
  final String searchQuery;
  final VoidCallback onTap;

  const ArtistSearchResultItem({
    super.key,
    required this.artistName,
    required this.songs,
    required this.onTap,
    this.searchQuery = '',
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cachedArt =
        ref.watch(artistAlbumArtProvider).getArtistArt(artistName);
    const double size = AppTokens.artSizeLarge;
    final Widget fallbackCover = CollectionCover(songs: songs, size: size);
    // errorBuilder replaces a sync existsSync() on the UI thread per row;
    // cacheWidth keeps a full-size artist photo from being decoded for a tile.
    final Widget artwork = AppRowArt(
      size: size,
      child: SizedBox(
        width: size,
        height: size,
        child: cachedArt != null
            ? Image.file(
                File(cachedArt),
                fit: BoxFit.cover,
                width: size,
                height: size,
                cacheWidth: 168,
                errorBuilder: (_, __, ___) => fallbackCover,
              )
            : fallbackCover,
      ),
    );
    final label = context.l10n.artistLabel(artistName);

    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.gutter - AppTokens.s3),
      child: AppListRow(
        tall: true,
        leading: artwork,
        title: label,
        titleWidget: Text.rich(
          TextSpan(
            children: highlightMatches(
              label,
              searchQuery,
              const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTokens.rowTitle(context),
        ),
        subtitle: context.l10n.queueSongCount(songs.length),
        subtitleMaxLines: 1,
        trailing: const AppIcon(
          AppIcons.chevronRight,
          color: AppTokens.fgTertiary,
        ),
        onTap: onTap,
      ),
    );
  }
}

/// A playlist hit in search, Favorites and the automatic ones included.
class PlaylistSearchResultItem extends StatelessWidget {
  final String name;
  final List<Song> songs;
  final bool automatic;
  final String searchQuery;
  final VoidCallback onTap;

  const PlaylistSearchResultItem({
    super.key,
    required this.name,
    required this.songs,
    required this.onTap,
    this.automatic = false,
    this.searchQuery = '',
  });

  @override
  Widget build(BuildContext context) {
    final String count = context.l10n.queueSongCount(songs.length);
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.gutter - AppTokens.s3),
      child: AppListRow(
        tall: true,
        leading: AppRowArt(
          size: AppTokens.artSizeLarge,
          child: CollectionCover(songs: songs, size: AppTokens.artSizeLarge),
        ),
        title: name,
        titleWidget: Text.rich(
          TextSpan(
            children: highlightMatches(
              name,
              searchQuery,
              const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTokens.rowTitle(context),
        ),
        subtitle: automatic
            ? context.l10n.detailFactPair(context.l10n.homeMadeForYou, count)
            : count,
        subtitleMaxLines: 1,
        trailing: const AppIcon(
          AppIcons.chevronRight,
          color: AppTokens.fgTertiary,
        ),
        onTap: onTap,
      ),
    );
  }
}

/// An album hit in search.
class AlbumSearchResultItem extends StatelessWidget {
  final String albumName;
  final String artistName;
  final List<Song> songs;
  final String searchQuery;
  final VoidCallback onTap;

  const AlbumSearchResultItem({
    super.key,
    required this.albumName,
    required this.artistName,
    required this.songs,
    required this.onTap,
    this.searchQuery = '',
  });

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.albumLabel(albumName);
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.gutter - AppTokens.s3),
      child: AppListRow(
        tall: true,
        leading: AppRowArt(
          size: AppTokens.artSizeLarge,
          child: CollectionCover(songs: songs, size: AppTokens.artSizeLarge),
        ),
        title: label,
        titleWidget: Text.rich(
          TextSpan(
            children: highlightMatches(
              label,
              searchQuery,
              const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTokens.rowTitle(context),
        ),
        subtitle: context.l10n.searchAlbumSubtitle(
          context.l10n.artistLabel(artistName),
          songs.length,
        ),
        subtitleMaxLines: 1,
        trailing: const AppIcon(
          AppIcons.chevronRight,
          color: AppTokens.fgTertiary,
        ),
        onTap: onTap,
      ),
    );
  }
}
