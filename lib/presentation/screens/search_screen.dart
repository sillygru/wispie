import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../l10n/l10n.dart';
import '../components/ambient_scaffold.dart';
import '../motion/motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/search_filter.dart';
import '../../domain/models/search_result.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../providers/search_provider.dart';
import '../../services/audio_player_manager.dart';
import '../../services/library_logic.dart';
import '../widgets/search_filter_chips.dart';
import '../widgets/search_result_item.dart';
import '../widgets/bulk_selection_bar.dart';
import '../../providers/selection_provider.dart';
import '../components/app_feedback.dart';
import '../components/app_section_header.dart';
import '../routes/app_page_route.dart';
import '../tokens/app_tokens.dart';
import 'song_list_screen.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';
import '../utils/wide_layout.dart';
import '../components/wide_track_table.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _query = '';
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    // Opening search should be type-and-go, so focus the field and select what
    // is in it; the next keystroke then replaces the query instead of appending.
    // Focus waits for the route transition to finish: raising the keyboard
    // while the page is still sliding in makes both animations fight for
    // frames, which read as lag or a slow-motion keyboard.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final animation = ModalRoute.of(context)?.animation;
      if (animation == null || animation.isCompleted) {
        _focusField();
        return;
      }
      late final AnimationStatusListener listener;
      listener = (status) {
        if (status != AnimationStatus.completed &&
            status != AnimationStatus.dismissed) {
          return;
        }
        animation.removeStatusListener(listener);
        if (mounted && status == AnimationStatus.completed) _focusField();
      };
      animation.addStatusListener(listener);
    });
  }

  void _focusField() {
    if (!mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _searchFocus.requestFocus();
    _searchController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _searchController.text.length,
    );
  }

  @override
  void dispose() {
    _searchFocus.unfocus();
    _searchController.dispose();
    _searchFocus.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        _query = value.toLowerCase().trim();
      });
    });
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _query = '';
    });
  }

  void _onEscape() {
    final selectionState = ref.read(selectionProvider);
    if (selectionState.isSelectionMode) {
      ref.read(selectionProvider.notifier).exitSelectionMode();
      return;
    }
    if (_query.isNotEmpty || _searchController.text.isNotEmpty) {
      _clearSearch();
      _searchFocus.unfocus();
      return;
    }
    if (mounted) Navigator.of(context).maybePop();
  }

  void _playFirstResult() {
    final results = ref.read(searchResultsProvider(_query)).asData?.value;
    if (results == null || results.isEmpty) return;
    final audioManager = ref.read(audioPlayerManagerProvider);
    final organized = _organizeResults(results, ref.read(searchFilterProvider));
    for (final item in organized) {
      if (item is SearchResult) {
        _playSearchResult(item, audioManager);
        return;
      }
    }
    if (organized.isEmpty) return;
    final first = organized.first;
    if (first is _ArtistGroup) {
      _showArtistSongs(
        first.artistName,
        first.results.map((r) => r.song).toList(),
      );
    } else if (first is _AlbumGroup) {
      _showAlbumSongs(
        first.albumName,
        first.artistName,
        first.results.map((r) => r.song).toList(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filterState = ref.watch(searchFilterProvider);
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final selectionState = ref.watch(selectionProvider);
    // The field takes focus on open (see initState); Esc clears or backs out,
    // Enter plays the top hit.
    final isWide = WideLayout.isWide(context);

    return PopScope(
      canPop: !selectionState.isSelectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (selectionState.isSelectionMode) {
          ref.read(selectionProvider.notifier).exitSelectionMode();
        }
      },
      child: CallbackShortcuts(
        bindings: isWide
            ? {const SingleActivator(LogicalKeyboardKey.escape): _onEscape}
            : const {},
        child: AmbientScaffold(
          appBar: AppBar(
            title: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isWide ? 560 : double.infinity,
                ),
                child: TextField(
                  controller: _searchController,
                  focusNode: _searchFocus,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _playFirstResult(),
                  style: const TextStyle(fontSize: 18),
                  decoration: InputDecoration(
                    hintText: context.l10n.searchFieldHint,
                    border: InputBorder.none,
                    hintStyle: TextStyle(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurfaceVariant
                          .withValues(alpha: 0.5),
                    ),
                  ),
                  onChanged: _onSearchChanged,
                ),
              ),
            ),
            actions: [
              if (_query.isNotEmpty)
                IconButton(
                  icon: const AppIcon(AppIcons.close),
                  onPressed: _clearSearch,
                ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(56),
              child: Container(
                padding: const EdgeInsets.only(bottom: 8),
                alignment: Alignment.centerLeft,
                child: WideContentCenter(
                  child: const Align(
                    alignment: Alignment.centerLeft,
                    child: SearchFilterChips(),
                  ),
                ),
              ),
            ),
          ),
          body: _query.isEmpty
              ? _buildEmptyState(context)
              : _buildSearchResults(context, audioManager, filterState),
          bottomNavigationBar:
              selectionState.isSelectionMode ? const BulkSelectionBar() : null,
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return AppEmptyState(
      icon: AppIcons.search,
      title: context.l10n.searchEmptyTitle,
      message: context.l10n.searchEmptyMessage,
    );
  }

  Widget _buildSearchResults(
    BuildContext context,
    AudioPlayerManager audioManager,
    SearchFilterState filterState,
  ) {
    final searchResultsAsync = ref.watch(searchResultsProvider(_query));

    return searchResultsAsync.when(
      data: (results) {
        if (results.isEmpty) {
          return _buildNoResultsState(context);
        }

        // Group results based on filter state
        final displayResults = _organizeResults(results, filterState);

        // Desktop spreads Artists/Albums into grids with result counts
        // instead of stretching phone rows across a wide window.
        if (WideLayout.isWide(context)) {
          return _buildWideResults(context, audioManager, displayResults);
        }

        return WideContentCenter(
          child: ListView.builder(
            padding: const EdgeInsets.only(
              top: AppTokens.s2,
              bottom: AppTokens.scrollBottomInset,
            ),
            itemCount: displayResults.length,
            itemBuilder: (context, index) {
              if (!context.mounted) return const SizedBox.shrink();
              final item = displayResults[index];
              return _buildResultItem(item, audioManager, context);
            },
          ),
        );
      },
      loading: () => const AppLoading(),
      error: (err, stack) => AppEmptyState(
        icon: AppIcons.error,
        title: context.l10n.searchFailed,
        message: '$err',
        tone: AppTone.danger,
      ),
    );
  }

  Widget _buildNoResultsState(BuildContext context) {
    return AppEmptyState(
      icon: AppIcons.searchOff,
      title: context.l10n.searchNoResults(_query),
      message: context.l10n.searchNoResultsHint,
    );
  }

  /// Wide results: artists and albums as compact grids with counts, songs
  /// as a track table. Narrow windows keep the single phone list in
  /// [_buildSearchResults].
  Widget _buildWideResults(
    BuildContext context,
    AudioPlayerManager audioManager,
    List<dynamic> displayResults,
  ) {
    final artists = displayResults.whereType<_ArtistGroup>().toList();
    final albums = displayResults.whereType<_AlbumGroup>().toList();
    final songs = displayResults.whereType<SearchResult>().toList();
    if (artists.isEmpty && albums.isEmpty && songs.isEmpty) {
      return _buildNoResultsState(context);
    }
    final columns = WideLayout.gridColumns(context, base: 4);

    return WideContentCenter(
      child: CustomScrollView(
        physics: const MotionScrollPhysics(),
        slivers: [
          // Songs first: a query is usually a song, and artists/albums are the
          // ways into more of the library rather than the answer.
          if (songs.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: AppSectionHeader(
                  label: context.l10n.searchSongsSection(songs.length)),
            ),
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: AppTokens.s3),
                child: WideTrackTableHeader(showAlbum: true),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s3),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    if (!context.mounted) return const SizedBox.shrink();
                    return _buildWideSongItem(songs[index], audioManager);
                  },
                  childCount: songs.length,
                ),
              ),
            ),
          ],
          if (artists.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: AppSectionHeader(
                  label: context.l10n.searchArtistsSection(artists.length)),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s4),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: 76,
                  crossAxisSpacing: AppTokens.s3,
                  mainAxisSpacing: AppTokens.s2,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    if (!context.mounted) return const SizedBox.shrink();
                    final group = artists[index];
                    return _WideBrowseCard(
                      title: group.artistName,
                      subtitle:
                          context.l10n.libraryTrackCount(group.results.length),
                      onTap: () => _showArtistSongs(
                        group.artistName,
                        group.results.map((r) => r.song).toList(),
                      ),
                    );
                  },
                  childCount: artists.length,
                ),
              ),
            ),
          ],
          if (albums.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: AppSectionHeader(
                  label: context.l10n.searchAlbumsSection(albums.length)),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s4),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: 76,
                  crossAxisSpacing: AppTokens.s3,
                  mainAxisSpacing: AppTokens.s2,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    if (!context.mounted) return const SizedBox.shrink();
                    final group = albums[index];
                    return _WideBrowseCard(
                      title: group.albumName,
                      subtitle: context.l10n.searchAlbumSubtitle(
                          group.artistName, group.results.length),
                      onTap: () => _showAlbumSongs(
                        group.albumName,
                        group.artistName,
                        group.results.map((r) => r.song).toList(),
                      ),
                    );
                  },
                  childCount: albums.length,
                ),
              ),
            ),
          ],
          const SliverPadding(
            padding: EdgeInsets.only(bottom: AppTokens.scrollBottomInset),
          ),
        ],
      ),
    );
  }

  /// Wide song rows use the shared track table: hover wash, duration
  /// column and right-click menu built in.
  Widget _buildWideSongItem(
      SearchResult item, AudioPlayerManager audioManager) {
    final song = item.song;
    return WideTrackRow(
      song: song,
      heroTagPrefix: 'search',
      showAlbum: true,
      onTap: () => _playSearchResult(item, audioManager),
    );
  }

  List<dynamic> _organizeResults(
    List<SearchResult> results,
    SearchFilterState filterState,
  ) {
    // When filtering by specific types, show appropriate groupings
    // Note: When "All" is selected with artists/albums, we still want to show grouped results
    final showArtists =
        filterState.artists || (filterState.all && _hasArtistMatches(results));
    final showAlbums =
        filterState.albums || (filterState.all && _hasAlbumMatches(results));
    final showSongs =
        filterState.songs || filterState.all || filterState.lyrics;

    final lowerQuery = _query.toLowerCase().trim();

    if (showArtists && !showSongs && !showAlbums) {
      // Group by artist (only artists filter selected)
      final artistGroups = <String, List<SearchResult>>{};
      for (final result in results) {
        final parsed = LibraryLogic.splitArtistNames(result.song.artist);
        final artists = parsed.isEmpty ? [result.song.artist] : parsed;
        for (final artist in artists) {
          if (result.matchedArtist ||
              artist.toLowerCase().contains(lowerQuery)) {
            artistGroups.putIfAbsent(artist, () => []).add(result);
          }
        }
      }
      return artistGroups.entries
          .map((e) => _ArtistGroup(e.key, e.value))
          .toList();
    }

    if (showAlbums && !showSongs && !showArtists) {
      // Group by album (only albums filter selected)
      final albumGroups = <String, List<SearchResult>>{};
      for (final result in results) {
        if (result.matchedAlbum ||
            result.song.album.toLowerCase().contains(lowerQuery)) {
          final key = '${result.song.album}|${result.song.artist}';
          albumGroups.putIfAbsent(key, () => []).add(result);
        }
      }
      return albumGroups.entries
          .map((e) => _AlbumGroup(
                e.value.first.song.album,
                e.value.first.song.artist,
                e.value,
              ))
          .toList();
    }

    // When multiple types are selected (e.g., All + Artists, or All + Albums),
    // show sections for each type
    if ((filterState.all || filterState.songs) && (showArtists || showAlbums)) {
      final organized = <dynamic>[];

      // Songs lead: a query is usually a song, and an artist or album row is a
      // way into more of the library rather than the answer itself.
      if (showSongs) {
        final songResults = results
            .where((r) =>
                r.matchedTitle ||
                r.hasLyricsMatch ||
                (filterState.songs && (r.matchedTitle || r.hasLyricsMatch)))
            .toList();
        if (songResults.isNotEmpty) {
          organized.add(_SectionHeader(context.l10n.gradientDetailSongs));
          organized.addAll(songResults);
        }
      }

      // Add artists section
      if (showArtists) {
        final artistGroups = <String, List<SearchResult>>{};
        for (final result in results) {
          final parsed = LibraryLogic.splitArtistNames(result.song.artist);
          final artists = parsed.isEmpty ? [result.song.artist] : parsed;
          for (final artist in artists) {
            if (result.matchedArtist ||
                artist.toLowerCase().contains(lowerQuery)) {
              artistGroups.putIfAbsent(artist, () => []).add(result);
            }
          }
        }
        if (artistGroups.isNotEmpty) {
          organized.add(_SectionHeader(context.l10n.searchFilterArtists));
          organized.addAll(
            artistGroups.entries.map((e) => _ArtistGroup(e.key, e.value)),
          );
        }
      }

      // Add albums section
      if (showAlbums) {
        final albumGroups = <String, List<SearchResult>>{};
        for (final result in results) {
          if (result.matchedAlbum ||
              result.song.album.toLowerCase().contains(lowerQuery)) {
            final key = '${result.song.album}|${result.song.artist}';
            albumGroups.putIfAbsent(key, () => []).add(result);
          }
        }
        if (albumGroups.isNotEmpty) {
          organized.add(_SectionHeader(context.l10n.gradientDetailAlbums));
          organized.addAll(
            albumGroups.entries.map((e) => _AlbumGroup(
                  e.value.first.song.album,
                  e.value.first.song.artist,
                  e.value,
                )),
          );
        }
      }

      return organized;
    }

    // Default: return all results as individual items
    return results;
  }

  bool _hasArtistMatches(List<SearchResult> results) {
    final lowerQuery = _query.toLowerCase().trim();
    if (lowerQuery.isEmpty) return false;
    return results.any((r) =>
        r.matchedArtist ||
        r.song.artist.toLowerCase().contains(lowerQuery) ||
        LibraryLogic.splitArtistNames(r.song.artist)
            .any((a) => a.toLowerCase().contains(lowerQuery)));
  }

  bool _hasAlbumMatches(List<SearchResult> results) {
    final lowerQuery = _query.toLowerCase().trim();
    if (lowerQuery.isEmpty) return false;
    return results.any((r) =>
        r.matchedAlbum || r.song.album.toLowerCase().contains(lowerQuery));
  }

  Widget _buildResultItem(
    dynamic item,
    AudioPlayerManager audioManager,
    BuildContext context,
  ) {
    final allSongs = ref.watch(songsProvider).asData?.value ?? [];

    if (item is SearchResult) {
      return SearchResultItem(
        result: item,
        searchQuery: _query,
        heroTagPrefix: 'search',
        onTap: () => _playSearchResult(item, audioManager),
      );
    } else if (item is _ArtistGroup) {
      final artistMap = LibraryLogic.groupByArtist(allSongs);
      final artistKey = item.artistName.trim().toLowerCase() == 'unknown artist'
          ? ''
          : item.artistName;
      final fullArtistSongs =
          artistMap[artistKey] ?? item.results.map((r) => r.song).toList();
      return ArtistSearchResultItem(
        artistName: item.artistName,
        songs: fullArtistSongs,
        onTap: () => _showArtistSongs(item.artistName, fullArtistSongs),
      );
    } else if (item is _AlbumGroup) {
      final albumMap = LibraryLogic.groupByAlbum(allSongs);
      final albumKey = item.albumName.trim().toLowerCase() == 'unknown album'
          ? ''
          : item.albumName;
      final fullAlbumSongs = albumMap['${item.albumName}|${item.artistName}'] ??
          albumMap[albumKey] ??
          item.results.map((r) => r.song).toList();
      return AlbumSearchResultItem(
        albumName: item.albumName,
        artistName: item.artistName,
        songs: fullAlbumSongs,
        onTap: () =>
            _showAlbumSongs(item.albumName, item.artistName, fullAlbumSongs),
      );
    } else if (item is _SectionHeader) {
      return AppSectionHeader(label: item.title);
    }
    return const SizedBox.shrink();
  }

  void _playSearchResult(SearchResult result, AudioPlayerManager audioManager) {
    if (!mounted) return;
    audioManager.playSong(result.song);
  }

  void _showArtistSongs(String artistName, List<Song> songs) {
    context.pushApp(SongListScreen(
      title: context.l10n.artistLabel(artistName),
      songs: songs,
      isArtist: true,
      artistName: artistName,
    ));
  }

  void _showAlbumSongs(String albumName, String artistName, List<Song> songs) {
    context.pushApp(SongListScreen(
      title: context.l10n.albumLabel(albumName),
      songs: songs,
      isAlbum: true,
      albumName: albumName,
      artistName: artistName,
    ));
  }
}

/// Compact wide-window browse card for artist/album hits: full name on
/// hover via tooltip, count below, hover wash and click cursor.
class _WideBrowseCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _WideBrowseCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  State<_WideBrowseCard> createState() => _WideBrowseCardState();
}

class _WideBrowseCardState extends State<_WideBrowseCard> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.title,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: AppTokens.dFast,
            curve: AppTokens.cStandard,
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.s3,
              vertical: AppTokens.s2,
            ),
            decoration: BoxDecoration(
              color: _hovering ? AppTokens.surface(2) : AppTokens.surface(1),
              borderRadius: AppTokens.brMd,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.rowTitle(context).copyWith(fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.rowSubtitle(context).copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Helper classes for grouping
class _ArtistGroup {
  final String artistName;
  final List<SearchResult> results;
  _ArtistGroup(this.artistName, this.results);
}

class _AlbumGroup {
  final String albumName;
  final String artistName;
  final List<SearchResult> results;
  _AlbumGroup(this.albumName, this.artistName, this.results);
}

class _SectionHeader {
  final String title;
  const _SectionHeader(this.title);
}
