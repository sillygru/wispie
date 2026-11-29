import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/search_result.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/artist_album_art_provider.dart';
import '../../providers/providers.dart';
import '../../providers/selection_provider.dart';
import '../motion/motion.dart';
import 'album_art_image.dart';
import 'collection_cover.dart';
import 'lyrics_match_widget.dart';
import 'song_options_menu.dart';
import '../tokens/app_tokens.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';

/// Widget for displaying a search result item
class SearchResultItem extends ConsumerWidget {
  final SearchResult result;
  final String searchQuery;
  final VoidCallback onTap;
  final String? heroTagPrefix;

  const SearchResultItem({
    super.key,
    required this.result,
    required this.searchQuery,
    required this.onTap,
    this.heroTagPrefix,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = result.song;
    final userData = ref.watch(userDataProvider);
    final selectionState = ref.watch(selectionProvider);
    final isSelected = selectionState.selectedFilenames.contains(song.filename);
    final isSuggestLess = userData.isSuggestLess(song.filename);
    final isFavorite = userData.isFavorite(song.filename);

    final heroTag = heroTagPrefix != null
        ? '${heroTagPrefix}_${song.filename}'
        : 'search_result_${song.filename}';

    return AnimatedContainer(
      duration: MotionTokens.short,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: isSelected
            ? Theme.of(context)
                .colorScheme
                .primaryContainer
                .withValues(alpha: 0.3)
            : Theme.of(context).cardTheme.color,
        borderRadius: AppTokens.brSm,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: AppTokens.brSm,
        child: InkWell(
          borderRadius: AppTokens.brSm,
          onTap: selectionState.isSelectionMode
              ? () {
                  if (!context.mounted) return;
                  ref
                      .read(selectionProvider.notifier)
                      .toggleSelection(song.filename);
                }
              : onTap,
          onLongPress: () {
            if (!context.mounted) return;
            if (!selectionState.isSelectionMode) {
              ref
                  .read(selectionProvider.notifier)
                  .enterSelectionMode(song.filename);
              MotionHaptics.heavy();
            } else {
              showSongOptionsMenu(
                context,
                ref,
                song.filename,
                song.title,
                song: song,
              );
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Hero(
                      tag: heroTag,
                      child: Stack(
                        children: [
                          AnimatedScale(
                            duration: MotionTokens.short,
                            scale: isSelected ? 0.8 : 1.0,
                            child: ClipRRect(
                              borderRadius: AppTokens.brSm,
                              child: AlbumArtImage(
                                url: song.coverUrl ?? '',
                                filename: song.filename,
                                width: 56,
                                height: 56,
                                fit: BoxFit.cover,
                                memCacheWidth: 112,
                                memCacheHeight: 112,
                              ),
                            ),
                          ),
                          if (isSelected)
                            Positioned.fill(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.6),
                                  borderRadius: AppTokens.brSm,
                                ),
                                child: const AppIcon(
                                  AppIcons.tick,
                                  color: Colors.white,
                                  size: 32,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildTitle(context, isSuggestLess),
                          const SizedBox(height: 4),
                          _buildSubtitle(context, isSuggestLess),
                          if (result.hasLyricsMatch) ...[
                            const SizedBox(height: 4),
                            LyricsMatchWidget(
                              lyricsMatch: result.lyricsMatch!,
                              searchQuery: searchQuery,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (isFavorite && !selectionState.isSelectionMode) ...[
                      const SizedBox(width: 8),
                      AppIcon(
                        AppIcons.favorite,
                        size: 18,
                        color: AppTokens.danger.withValues(alpha: 0.7),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTitle(BuildContext context, bool isSuggestLess) {
    final theme = Theme.of(context);
    final titleSpans = _buildHighlightedText(
      result.song.title,
      searchQuery,
      TextStyle(
        fontWeight: FontWeight.w600,
        fontSize: 16,
        color: isSuggestLess
            ? theme.colorScheme.onSurface.withValues(alpha: 0.5)
            : theme.colorScheme.onSurface,
        decoration: isSuggestLess ? TextDecoration.lineThrough : null,
      ),
    );

    return RichText(
      text: TextSpan(children: titleSpans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildSubtitle(BuildContext context, bool isSuggestLess) {
    final theme = Theme.of(context);
    final subtitle = '${result.song.artist} • ${result.song.album}';
    final subtitleSpans = _buildHighlightedText(
      subtitle,
      searchQuery,
      TextStyle(
        fontSize: 13,
        color: theme.colorScheme.onSurfaceVariant.withValues(
          alpha: isSuggestLess ? 0.5 : 1.0,
        ),
      ),
    );

    return RichText(
      text: TextSpan(children: subtitleSpans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// Builds text spans with the search query highlighted in bold
  List<TextSpan> _buildHighlightedText(
    String text,
    String query,
    TextStyle baseStyle,
  ) {
    if (query.isEmpty) {
      return [TextSpan(text: text, style: baseStyle)];
    }

    final spans = <TextSpan>[];
    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase().trim();

    if (lowerQuery.isEmpty) {
      return [TextSpan(text: text, style: baseStyle)];
    }

    int currentIndex = 0;
    int matchIndex = lowerText.indexOf(lowerQuery, currentIndex);

    while (matchIndex != -1) {
      // Add text before match
      if (matchIndex > currentIndex) {
        spans.add(TextSpan(
          text: text.substring(currentIndex, matchIndex),
          style: baseStyle,
        ));
      }

      // Add highlighted match
      final matchEnd = matchIndex + lowerQuery.length;
      spans.add(TextSpan(
        text: text.substring(matchIndex, matchEnd),
        style: baseStyle.copyWith(
          fontWeight: FontWeight.bold,
          color: baseStyle.color,
        ),
      ));

      currentIndex = matchEnd;
      matchIndex = lowerText.indexOf(lowerQuery, currentIndex);
    }

    // Add remaining text
    if (currentIndex < text.length) {
      spans.add(TextSpan(
        text: text.substring(currentIndex),
        style: baseStyle,
      ));
    }

    return spans;
  }
}

/// Widget for displaying artist search results
class ArtistSearchResultItem extends ConsumerWidget {
  final String artistName;
  final List<Song> songs;
  final VoidCallback onTap;

  const ArtistSearchResultItem({
    super.key,
    required this.artistName,
    required this.songs,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cachedArt =
        ref.watch(artistAlbumArtProvider).getArtistArt(artistName);
    // errorBuilder replaces a sync existsSync() on the UI thread per row;
    // cacheWidth keeps a full-size artist photo from being decoded for 56px.
    final Widget fallbackCover = CollectionCover(songs: songs, size: 56);
    final Widget artworkWidget = cachedArt != null
        ? ClipRRect(
            borderRadius: AppTokens.brSm,
            child: Image.file(
              File(cachedArt),
              fit: BoxFit.cover,
              width: 56,
              height: 56,
              cacheWidth: 168,
              errorBuilder: (_, __, ___) => fallbackCover,
            ),
          )
        : fallbackCover;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: theme.cardTheme.color,
        borderRadius: AppTokens.brSm,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: AppTokens.brSm,
        child: InkWell(
          borderRadius: AppTokens.brSm,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              children: [
                Hero(
                  tag: 'artist_$artistName',
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: artworkWidget,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.artistLabel(artistName),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        context.l10n.queueSongCount(songs.length),
                        style: TextStyle(
                          fontSize: 13,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                AppIcon(
                  AppIcons.chevronRight,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Widget for displaying album search results
class AlbumSearchResultItem extends StatelessWidget {
  final String albumName;
  final String artistName;
  final List<Song> songs;
  final VoidCallback onTap;

  const AlbumSearchResultItem({
    super.key,
    required this.albumName,
    required this.artistName,
    required this.songs,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: theme.cardTheme.color,
        borderRadius: AppTokens.brSm,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: AppTokens.brSm,
        child: InkWell(
          borderRadius: AppTokens.brSm,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              children: [
                Hero(
                  tag: 'album_${albumName}_$artistName',
                  child: CollectionCover(songs: songs, size: 56),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.albumLabel(albumName),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        context.l10n.artistLabel(artistName),
                        style: TextStyle(
                          fontSize: 13,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        context.l10n.queueSongCount(songs.length),
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurfaceVariant
                              .withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                ),
                AppIcon(
                  AppIcons.chevronRight,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
