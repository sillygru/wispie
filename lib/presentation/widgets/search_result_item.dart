import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/search_result.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/artist_album_art_provider.dart';
import '../../providers/providers.dart';
import '../../providers/selection_provider.dart';
import '../../providers/settings_provider.dart';
import '../components/app_icon.dart';
import '../components/app_list_row.dart';
import '../components/pop_icon.dart';
import '../components/selection_marks.dart';
import '../components/song_cover_anchor.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import 'album_art_image.dart';
import 'collection_cover.dart';
import 'lyrics_match_widget.dart';
import 'song_options_menu.dart';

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
    final song = ref.watch(
          songsByFilenameProvider
              .select((byFilename) => byFilename[result.song.filename]),
        ) ??
        result.song;
    final isSelectionMode =
        ref.watch(selectionProvider.select((s) => s.isSelectionMode));
    final isSelected =
        ref.watch(selectionProvider.select((s) => s.contains(song.filename)));
    final isFavorite =
        ref.watch(userDataProvider.select((d) => d.isFavorite(song.filename)));
    final isSuggestLess = ref
        .watch(userDataProvider.select((d) => d.isSuggestLess(song.filename)));
    final coverFit = coverFitFor(
      ref.watch(settingsProvider.select((s) => s.coverSizingMode)),
    );
    final accent = AppTokens.accentOf(context, ref);
    final currentSong =
        ref.watch(audioPlayerManagerProvider).currentSongNotifier;
    return SongCoverScope(
        child: ValueListenableBuilder<Song?>(
      valueListenable: currentSong,
      builder: (context, current, _) => _build(
        context,
        ref,
        song: song,
        accent: accent,
        coverFit: coverFit,
        isSelectionMode: isSelectionMode,
        isSelected: isSelected,
        isFavorite: isFavorite,
        isSuggestLess: isSuggestLess,
        isActive: isSelected || current?.filename == song.filename,
      ),
    ));
  }

  Widget _build(
    BuildContext context,
    WidgetRef ref, {
    required Song song,
    required Color accent,
    required BoxFit coverFit,
    required bool isSelectionMode,
    required bool isSelected,
    required bool isFavorite,
    required bool isSuggestLess,
    required bool isActive,
  }) {
    final titleColor = isActive
        ? accent
        : AppTokens.fg(
            isSuggestLess ? AppTokens.aTertiary : AppTokens.aPrimary);
    final titleStyle = AppTokens.rowTitle(context).copyWith(
      color: titleColor,
      decoration: isSuggestLess ? TextDecoration.lineThrough : null,
      decorationColor: titleColor,
    );
    final subtitleStyle = AppTokens.rowSubtitle(context).copyWith(
      color: AppTokens.fg(
        isSuggestLess ? AppTokens.aTertiary : AppTokens.aSecondary,
      ),
    );
    final emphasis = TextStyle(
      fontWeight: FontWeight.w700,
      color: accent,
    );
    final byline = [
      song.artist,
      if (song.album.trim().isNotEmpty) song.album,
    ].join('  ·  ');

    void openMenu() => showSongOptionsMenu(
          context,
          ref,
          song.filename,
          song.title,
          song: song,
        );

    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.gutter - AppTokens.s3),
      child: AppListRow(
        accent: accent,
        isActive: isActive,
        isDimmed: isSuggestLess,
        tall: true,
        title: song.title,
        titleWidget: Text.rich(
          TextSpan(
            children: highlightMatches(song.title, searchQuery, emphasis),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: titleStyle,
        ),
        subtitleWidget: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text.rich(
              TextSpan(
                children: highlightMatches(byline, searchQuery, emphasis),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: subtitleStyle,
            ),
            if (result.hasLyricsMatch)
              LyricsMatchWidget(
                lyricsMatch: result.lyricsMatch!,
                searchQuery: searchQuery,
              ),
          ],
        ),
        onTap: isSelectionMode
            ? () => SongSelection.toggle(ref, song, scope: selectionScope)
            : onTap,
        onLongPress: () => SongSelection.longPress(
          ref,
          song,
          scope: selectionScope,
          orElse: openMenu,
        ),
        leading: SizedBox(
          width: AppTokens.artSizeLarge,
          height: AppTokens.artSizeLarge,
          child: Stack(
            fit: StackFit.expand,
            children: [
              SongCoverAnchor(
                child: AppRowArt(
                  size: AppTokens.artSizeLarge,
                  child: AlbumArtImage(
                    url: song.coverUrl ?? '',
                    filename: song.filename,
                    width: AppTokens.artSizeLarge,
                    height: AppTokens.artSizeLarge,
                    fit: coverFit,
                    memCacheWidth: 140,
                  ),
                ),
              ),
            ],
          ),
        ),
        trailing: SelectionTrailing(
          selecting: isSelectionMode,
          selected: isSelected,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                button: true,
                label: isFavorite
                    ? context.l10n.songMenuRemoveFavorite
                    : context.l10n.songMenuAddFavorite,
                child: PopIcon(
                  isActive: isFavorite,
                  activeColor: accent,
                  inactiveColor: AppTokens.fgTertiary,
                  size: 20,
                  onTap: () => ref
                      .read(userDataProvider.notifier)
                      .toggleFavorite(song.filename, remoteSong: song),
                ),
              ),
              IconButton(
                iconSize: 20,
                visualDensity: VisualDensity.compact,
                tooltip: context.l10n.songMenuTitle,
                icon: const AppIcon(
                  AppIcons.moreVert,
                  color: AppTokens.fgSecondary,
                ),
                onPressed: openMenu,
              ),
            ],
          ),
        ),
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
    final Widget artwork = ClipOval(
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
          style: AppTokens.rowTitle(context).copyWith(fontSize: 16.5),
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
          style: AppTokens.rowTitle(context).copyWith(fontSize: 16.5),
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
          style: AppTokens.rowTitle(context).copyWith(fontSize: 16.5),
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
