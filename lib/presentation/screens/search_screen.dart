import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/search_filter.dart';
import '../../domain/models/search_result.dart';
import '../../l10n/l10n.dart';
import '../../models/playlist.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../providers/search_provider.dart';
import '../../providers/selection_provider.dart';
import '../../services/library_logic.dart';
import '../components/ambient_scaffold.dart';
import '../components/app_feedback.dart';
import '../components/app_search_field.dart';
import '../components/app_section_header.dart';
import '../components/wide_track_table.dart';
import '../motion/motion.dart';
import '../routes/app_page_route.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import '../utils/wide_layout.dart';
import '../widgets/bulk_selection_bar.dart';
import '../widgets/search_filter_chips.dart';
import '../widgets/search_result_item.dart';
import 'song_list_screen.dart';
import '../../domain/models/play_source.dart';
import '../routes/shell_tab_navigator.dart';
import '../../providers/recent_albums_provider.dart';
import '../widgets/song_list_item.dart';
import 'home_sections.dart';

/// A tab on phones and a page of its own in wide windows.
class SearchScreen extends ConsumerStatefulWidget {
  final ScrollController? scrollController;

  /// Asks for the keyboard whenever it changes.
  final Listenable? focusRequests;

  const SearchScreen({super.key, this.scrollController, this.focusRequests});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  /// Short enough to feel live, long enough that a fast typist does not
  /// queue a search per letter.
  static const Duration _debounce = Duration(milliseconds: 90);

  /// How far in the page is when it asks for the keyboard.
  static const double _focusAt = 0.7;

  /// Playlists shown before the songs; the rest wait behind their own filter.
  static const int _playlistPreview = 3;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  late final ScrollController _scroll =
      widget.scrollController ?? ScrollController();
  String _query = '';
  Timer? _debounceTimer;

  /// The last answer, kept on screen while the next query runs so typing never
  /// flashes a spinner or an empty list.
  List<SearchResult>? _shown;
  String _shownQuery = '';

  _SearchView? _view;
  Object? _viewResults;
  SearchFilterState? _viewFilter;
  Object? _viewPlaylists;
  final Map<String, List<String>> _artistSplits = {};

  @override
  void initState() {
    super.initState();
    widget.focusRequests?.addListener(_focusField);
    if (widget.focusRequests != null) return;
    // Opening search should be type-and-go, so focus the field and select what
    // is in it. The keyboard takes a moment to answer, so it is asked for just
    // before the page lands and starts moving as the page stops.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final animation = ModalRoute.of(context)?.animation;
      if (animation == null || animation.isCompleted) {
        _focusField();
        return;
      }
      late final VoidCallback listener;
      listener = () {
        if (animation.value < _focusAt && !animation.isDismissed) return;
        animation.removeListener(listener);
        if (!animation.isDismissed) _focusField();
      };
      animation.addListener(listener);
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
    widget.focusRequests?.removeListener(_focusField);
    _searchFocus.unfocus();
    _searchController.dispose();
    _searchFocus.dispose();
    if (widget.scrollController == null) _scroll.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounceTimer?.cancel();
    final next = value.toLowerCase().trim();
    if (next.isEmpty) {
      _setQuery('');
      return;
    }
    _debounceTimer = Timer(_debounce, () {
      if (mounted) _setQuery(next);
    });
  }

  void _setQuery(String next) {
    if (next == _query) return;
    setState(() => _query = next);
    if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
  }

  void _clearSearch() {
    _debounceTimer?.cancel();
    _searchController.clear();
    _setQuery('');
    _searchFocus.requestFocus();
  }

  void _onEscape() {
    if (ref.read(selectionProvider).isSelectionMode) {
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
    final view = _view;
    if (view == null || _shownQuery != _query) return;
    if (view.songs.isNotEmpty) {
      _playSearchResult(view.songs.first);
    } else if (view.playlists.isNotEmpty) {
      _openPlaylist(view.playlists.first);
    } else if (view.artists.isNotEmpty) {
      final group = view.artists.first;
      _showArtistSongs(group.artistName, _artistSongs(group));
    } else if (view.albums.isNotEmpty) {
      final group = view.albums.first;
      _showAlbumSongs(group.albumName, group.artistName, _albumSongs(group));
    }
  }

  @override
  Widget build(BuildContext context) {
    final filterState = ref.watch(searchFilterProvider);
    final isSelectionMode =
        ref.watch(selectionProvider.select((s) => s.isSelectionMode));
    final isWide = WideLayout.isWide(context);
    final accent = AppTokens.accentOf(context, ref);

    var isSearching = false;
    Object? error;
    if (_query.isNotEmpty) {
      final async = ref.watch(searchResultsProvider(_query));
      isSearching = async.isLoading;
      if (async.hasValue && !async.isLoading) {
        _shown = async.value;
        _shownQuery = _query;
      } else if (async.hasError && !async.isLoading) {
        error = async.error;
      }
    } else {
      _shown = null;
      _shownQuery = '';
    }

    final results = _shown;
    final playlists = ref.watch(
      userDataProvider.select((data) => (data.playlists, data.favorites)),
    );
    final view =
        results == null ? null : _viewFor(results, filterState, playlists);

    final Widget body;
    final String bodyKey;
    if (_query.isEmpty) {
      bodyKey = 'empty';
      body = (isWide ? null : _suggestions()) ??
          AppEmptyState(
            icon: AppIcons.search,
            title: context.l10n.searchEmptyTitle,
            message: context.l10n.searchEmptyMessage,
          );
    } else if (error != null && view == null) {
      bodyKey = 'error';
      body = AppEmptyState(
        icon: AppIcons.error,
        title: context.l10n.searchFailed,
        message: '$error',
        tone: AppTone.danger,
      );
    } else if (view == null) {
      bodyKey = 'loading';
      body = const SizedBox.shrink();
    } else if (view.isEmpty) {
      bodyKey = 'none';
      body = AppEmptyState(
        icon: AppIcons.searchOff,
        title: context.l10n.searchNoResults(_shownQuery),
        message: context.l10n.searchNoResultsHint,
      );
    } else {
      bodyKey = 'results';
      body = isWide ? _buildWideResults(context, view) : _buildResults(view);
    }

    final reduce = MotionPolicy.of(context).reduceMotion;

    final Widget field = AppSearchField(
      controller: _searchController,
      focusNode: _searchFocus,
      hint: context.l10n.searchFieldHint,
      onChanged: _onSearchChanged,
      onSubmitted: _playFirstResult,
      onClear: _clearSearch,
    );
    // Stale results stay put while the next query runs; this line is the only
    // sign that a newer answer is on its way.
    final Widget progress = AnimatedOpacity(
      opacity: isSearching && results != null ? 1 : 0,
      duration: reduce ? Duration.zero : AppTokens.dFast,
      child: SizedBox(
        height: 2,
        child: LinearProgressIndicator(
          color: accent,
          backgroundColor: Colors.transparent,
          minHeight: 2,
        ),
      ),
    );
    final Widget resultsArea = Stack(
      children: [
        Positioned.fill(
          child: AnimatedSwitcher(
            duration: reduce ? Duration.zero : AppTokens.dFast,
            switchInCurve: AppTokens.cStandard,
            switchOutCurve: AppTokens.cStandard,
            child: KeyedSubtree(key: ValueKey(bodyKey), child: body),
          ),
        ),
        if (!ShellTabScope.isEmbedded(context))
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SelectionBarSlot(),
          ),
      ],
    );

    return PopScope(
      canPop: !isSelectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (isSelectionMode) {
          ref.read(selectionProvider.notifier).exitSelectionMode();
        }
      },
      child: CallbackShortcuts(
        bindings: isWide
            ? {const SingleActivator(LogicalKeyboardKey.escape): _onEscape}
            : const {},
        child: AmbientScaffold(
          appBar: !isWide
              ? null
              : AppBar(
                  titleSpacing: 0,
                  title: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isWide ? 560 : double.infinity,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(right: AppTokens.s3),
                        child: field,
                      ),
                    ),
                  ),
                  bottom: PreferredSize(
                    preferredSize: const Size.fromHeight(52),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppTokens.s2),
                          child: WideContentCenter(
                            child: const Align(
                              alignment: Alignment.centerLeft,
                              child: SearchFilterChips(),
                            ),
                          ),
                        ),
                        progress,
                      ],
                    ),
                  ),
                ),
          body: isWide
              ? resultsArea
              : SafeArea(
                  bottom: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        height: kToolbarHeight,
                        alignment: AlignmentDirectional.centerStart,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppTokens.gutter,
                        ),
                        child: Text(
                          context.l10n.actionSearch,
                          style: AppTokens.screenTitle(context),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppTokens.gutter,
                          AppTokens.s2,
                          AppTokens.gutter,
                          AppTokens.s3,
                        ),
                        child: field,
                      ),
                      AnimatedSize(
                        duration: reduce ? Duration.zero : AppTokens.dFast,
                        curve: AppTokens.cStandard,
                        alignment: Alignment.topCenter,
                        child: _query.isEmpty
                            ? const SizedBox(width: double.infinity)
                            : const Align(
                                alignment: Alignment.centerLeft,
                                child: SearchFilterChips(),
                              ),
                      ),
                      progress,
                      Expanded(child: resultsArea),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  static const int _suggested = 3;
  static const int _suggestedSongs = 5;

  /// Something to open before anything is typed. Null in an empty library.
  Widget? _suggestions() {
    final artists = ref.watch(topArtistsProvider).take(_suggested).toList();
    final recent = ref.watch(recentAlbumsProvider);
    final albums =
        [...recent.week, ...recent.earlier].take(_suggested).toList();
    final songs =
        ref.watch(recommendationsProvider).take(_suggestedSongs).toList();
    if (artists.isEmpty && albums.isEmpty && songs.isEmpty) return null;
    final l10n = context.l10n;
    return ListView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: AppTokens.scrollBottomInset),
      children: [
        if (artists.isNotEmpty) ...[
          AppSectionHeader(label: l10n.searchFilterArtists),
          for (final (name, songs) in artists)
            ArtistSearchResultItem(
              artistName: name,
              songs: songs,
              searchQuery: '',
              onTap: () => _showArtistSongs(name, songs),
            ),
        ],
        if (albums.isNotEmpty) ...[
          AppSectionHeader(label: l10n.gradientDetailAlbums, large: true),
          for (final album in albums)
            AlbumSearchResultItem(
              albumName: album.name,
              artistName: album.songs.first.artist,
              songs: album.songs,
              searchQuery: '',
              onTap: () => _showAlbumSongs(
                album.name,
                album.songs.first.artist,
                album.songs,
              ),
            ),
        ],
        if (songs.isNotEmpty) ...[
          AppSectionHeader(label: l10n.gradientDetailSongs, large: true),
          for (final song in songs)
            SongListItem(
              song: song,
              heroTagPrefix: 'search_suggestion',
              onTap: () => ref.read(audioPlayerManagerProvider).playSong(
                    song,
                    contextQueue: songs,
                    origin: PlayOrigin.search,
                  ),
            ),
        ],
      ],
    );
  }

  /// Groups the ranked hits once per answer and filter, not once per frame.
  _SearchView _viewFor(
    List<SearchResult> results,
    SearchFilterState filter,
    Object playlists,
  ) {
    final cached = _view;
    if (cached != null &&
        identical(_viewResults, results) &&
        _viewFilter == filter &&
        _viewPlaylists == playlists) {
      return cached;
    }
    final view = _organize(results, filter, _shownQuery);
    if (filter.all || filter.playlists) {
      view.playlists = _matchingPlaylists(_shownQuery);
    }
    _viewPlaylists = playlists;
    _view = view;
    _viewResults = results;
    _viewFilter = filter;
    return view;
  }

  /// The listener's own lists first, then the automatic ones.
  List<_PlaylistHit> _matchingPlaylists(String query) {
    final l10n = context.l10n;
    final words = query.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
    bool matches(String name) {
      final String lower = name.toLowerCase();
      return words.every(lower.contains);
    }

    final data = ref.read(userDataProvider);
    final byFilename = ref.read(songsByFilenameProvider);
    List<Song> songsOf(Iterable<String> filenames) => [
          for (final filename in filenames)
            if (byFilename[filename] case final song?) song,
        ];
    _PlaylistHit hit(Playlist playlist) => (
          id: playlist.id,
          name: playlist.name,
          songs: songsOf(playlist.songs.map((song) => song.songFilename)),
          automatic: playlist.isRecommendation,
        );
    return [
      if (matches(l10n.libraryFavorites) ||
          l10n.searchFavoritesAliases.split(',').any(matches))
        (
          id: null,
          name: l10n.libraryFavorites,
          songs: songsOf(data.favorites),
          automatic: false,
        ),
      for (final playlist in data.playlists)
        if (!playlist.isRecommendation && matches(playlist.name)) hit(playlist),
      for (final playlist in data.playlists)
        if (playlist.isRecommendation &&
            !data.removedRecommendations.contains(playlist.id) &&
            matches(playlist.name))
          if (hit(playlist) case final found when found.songs.isNotEmpty) found,
    ];
  }

  /// Everything when playlists are what was asked for, otherwise a few.
  List<_PlaylistHit> _shownPlaylists(_SearchView view) =>
      _viewFilter?.playlists ?? false
          ? view.playlists
          : view.playlists.take(_playlistPreview).toList();

  Widget _playlistsHeader(_SearchView view, {required bool large}) {
    final bool all = _shownPlaylists(view).length == view.playlists.length;
    return AppSectionHeader(
      label: context.l10n.searchPlaylistsSection(view.playlists.length),
      large: large,
      actionLabel: all ? null : context.l10n.actionSeeAll,
      onActionTap: all
          ? null
          : () => ref
              .read(searchFilterProvider.notifier)
              .selectFilter(SearchFilterType.playlists),
    );
  }

  List<String> _splitArtists(String artist) => _artistSplits.putIfAbsent(
        artist,
        () {
          final parsed = LibraryLogic.splitArtistNames(artist);
          return parsed.isEmpty ? [artist] : parsed;
        },
      );

  _SearchView _organize(
    List<SearchResult> results,
    SearchFilterState filter,
    String query,
  ) {
    final lowerQuery = query.toLowerCase().trim();

    List<_ArtistGroup> artistGroups() {
      final groups = <String, List<SearchResult>>{};
      for (final result in results) {
        for (final artist in _splitArtists(result.song.artist)) {
          if (result.matchedArtist ||
              artist.toLowerCase().contains(lowerQuery)) {
            groups.putIfAbsent(artist, () => []).add(result);
          }
        }
      }
      return [
        for (final entry in groups.entries) _ArtistGroup(entry.key, entry.value)
      ];
    }

    List<_AlbumGroup> albumGroups() {
      final groups = <String, List<SearchResult>>{};
      for (final result in results) {
        if (result.matchedAlbum ||
            result.song.album.toLowerCase().contains(lowerQuery)) {
          groups
              .putIfAbsent(
                  '${result.song.album}|${result.song.artist}', () => [])
              .add(result);
        }
      }
      return [
        for (final group in groups.values)
          _AlbumGroup(group.first.song.album, group.first.song.artist, group),
      ];
    }

    bool hasArtistMatches() =>
        lowerQuery.isNotEmpty &&
        results.any((r) =>
            r.matchedArtist ||
            r.song.artist.toLowerCase().contains(lowerQuery) ||
            _splitArtists(r.song.artist)
                .any((a) => a.toLowerCase().contains(lowerQuery)));

    bool hasAlbumMatches() =>
        lowerQuery.isNotEmpty &&
        results.any((r) =>
            r.matchedAlbum || r.song.album.toLowerCase().contains(lowerQuery));

    final showArtists = filter.artists || (filter.all && hasArtistMatches());
    final showAlbums = filter.albums || (filter.all && hasAlbumMatches());
    final showSongs = filter.songs || filter.all || filter.lyrics;

    if (!showSongs && !showArtists && !showAlbums) return _SearchView();
    if (showArtists && !showSongs && !showAlbums) {
      return _SearchView(artists: artistGroups());
    }
    if (showAlbums && !showSongs && !showArtists) {
      return _SearchView(albums: albumGroups());
    }
    if ((filter.all || filter.songs) && (showArtists || showAlbums)) {
      // Songs lead: a query is usually a song, and an artist or album row is a
      // way into more of the library rather than the answer itself.
      return _SearchView(
        songs: showSongs
            ? [
                for (final r in results)
                  if (r.matchedTitle || r.hasLyricsMatch) r,
              ]
            : const [],
        artists: showArtists ? artistGroups() : const [],
        albums: showAlbums ? albumGroups() : const [],
      );
    }
    return _SearchView(songs: results);
  }

  List<Song> _artistSongs(_ArtistGroup group) {
    final artistKey = group.artistName.trim().toLowerCase() == 'unknown artist'
        ? ''
        : group.artistName;
    return ref.read(artistMapProvider)[artistKey] ??
        [for (final r in group.results) r.song];
  }

  List<Song> _albumSongs(_AlbumGroup group) {
    final albumMap = ref.read(albumMapProvider);
    final albumKey = group.albumName.trim().toLowerCase() == 'unknown album'
        ? ''
        : group.albumName;
    return albumMap['${group.albumName}|${group.artistName}'] ??
        albumMap[albumKey] ??
        [for (final r in group.results) r.song];
  }

  Widget _buildResults(_SearchView view) {
    // Read once per build; rows look their group up instead of regrouping the
    // library each.
    ref.watch(artistMapProvider);
    ref.watch(albumMapProvider);
    final scope = view.songScope;
    final query = _shownQuery;

    return WideContentCenter(
      child: CustomScrollView(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const MotionScrollPhysics(),
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: AppTokens.s2)),
          if (view.playlists.isNotEmpty) ...[
            SliverToBoxAdapter(child: _playlistsHeader(view, large: true)),
            SliverList.list(
              children: [
                for (final playlist in _shownPlaylists(view))
                  PlaylistSearchResultItem(
                    key: ValueKey('playlist_${playlist.id}'),
                    name: playlist.name,
                    songs: playlist.songs,
                    automatic: playlist.automatic,
                    searchQuery: query,
                    onTap: () => _openPlaylist(playlist),
                  ),
              ],
            ),
          ],
          if (view.songs.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: AppSectionHeader(
                label: context.l10n.searchSongsSection(view.songs.length),
                large: true,
              ),
            ),
            SliverList.builder(
              itemCount: view.songs.length,
              itemBuilder: (context, index) {
                final result = view.songs[index];
                return SearchResultItem(
                  key: ValueKey(result.song.filename),
                  result: result,
                  searchQuery: query,
                  selectionScope: scope,
                  onTap: () => _playSearchResult(result),
                );
              },
            ),
          ],
          if (view.artists.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: AppSectionHeader(
                label: context.l10n.searchArtistsSection(view.artists.length),
                large: true,
              ),
            ),
            SliverList.builder(
              itemCount: view.artists.length,
              itemBuilder: (context, index) {
                final group = view.artists[index];
                final songs = _artistSongs(group);
                return ArtistSearchResultItem(
                  key: ValueKey('artist_${group.artistName}'),
                  artistName: group.artistName,
                  songs: songs,
                  searchQuery: query,
                  onTap: () => _showArtistSongs(group.artistName, songs),
                );
              },
            ),
          ],
          if (view.albums.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: AppSectionHeader(
                label: context.l10n.searchAlbumsSection(view.albums.length),
                large: true,
              ),
            ),
            SliverList.builder(
              itemCount: view.albums.length,
              itemBuilder: (context, index) {
                final group = view.albums[index];
                final songs = _albumSongs(group);
                return AlbumSearchResultItem(
                  key: ValueKey('album_${group.albumName}|${group.artistName}'),
                  albumName: group.albumName,
                  artistName: group.artistName,
                  songs: songs,
                  searchQuery: query,
                  onTap: () => _showAlbumSongs(
                    group.albumName,
                    group.artistName,
                    songs,
                  ),
                );
              },
            ),
          ],
          const SliverPadding(
            padding: EdgeInsets.only(bottom: AppTokens.scrollBottomInset),
          ),
        ],
      ),
    );
  }

  /// Wide results: songs as a track table, artists and albums as compact grids
  /// with counts.
  Widget _buildWideResults(BuildContext context, _SearchView view) {
    ref.watch(artistMapProvider);
    ref.watch(albumMapProvider);
    final columns = WideLayout.gridColumns(context, base: 4);
    final scope = view.songScope;

    return WideContentCenter(
      child: CustomScrollView(
        controller: _scroll,
        physics: const MotionScrollPhysics(),
        slivers: [
          if (view.playlists.isNotEmpty) ...[
            SliverToBoxAdapter(child: _playlistsHeader(view, large: false)),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s4),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: 76,
                  crossAxisSpacing: AppTokens.s3,
                  mainAxisSpacing: AppTokens.s2,
                ),
                delegate: SliverChildListDelegate([
                  for (final playlist in _shownPlaylists(view))
                    _WideBrowseCard(
                      title: playlist.name,
                      subtitle:
                          context.l10n.libraryTrackCount(playlist.songs.length),
                      onTap: () => _openPlaylist(playlist),
                    ),
                ]),
              ),
            ),
          ],
          if (view.songs.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: AppSectionHeader(
                label: context.l10n.searchSongsSection(view.songs.length),
              ),
            ),
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: AppTokens.s3),
                child: WideTrackTableHeader(showAlbum: true),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s3),
              sliver: SliverList.builder(
                itemCount: view.songs.length,
                itemBuilder: (context, index) {
                  final result = view.songs[index];
                  return WideTrackRow(
                    key: ValueKey(result.song.filename),
                    song: result.song,
                    heroTagPrefix: 'search',
                    showAlbum: true,
                    selectionScope: scope,
                    onTap: () => _playSearchResult(result),
                  );
                },
              ),
            ),
          ],
          if (view.artists.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: AppSectionHeader(
                label: context.l10n.searchArtistsSection(view.artists.length),
              ),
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
                    final group = view.artists[index];
                    final songs = _artistSongs(group);
                    return _WideBrowseCard(
                      title: group.artistName,
                      subtitle: context.l10n.libraryTrackCount(songs.length),
                      onTap: () => _showArtistSongs(group.artistName, songs),
                    );
                  },
                  childCount: view.artists.length,
                ),
              ),
            ),
          ],
          if (view.albums.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: AppSectionHeader(
                label: context.l10n.searchAlbumsSection(view.albums.length),
              ),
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
                    final group = view.albums[index];
                    final songs = _albumSongs(group);
                    return _WideBrowseCard(
                      title: group.albumName,
                      subtitle: context.l10n
                          .searchAlbumSubtitle(group.artistName, songs.length),
                      onTap: () => _showAlbumSongs(
                        group.albumName,
                        group.artistName,
                        songs,
                      ),
                    );
                  },
                  childCount: view.albums.length,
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

  void _playSearchResult(SearchResult result) {
    if (!mounted) return;
    ref
        .read(audioPlayerManagerProvider)
        .playSong(result.song, origin: PlayOrigin.search);
  }

  void _openPlaylist(_PlaylistHit playlist) {
    context.pushApp(SongListScreen(
      title: playlist.name,
      songs: playlist.songs,
      playlistId: playlist.id,
    ));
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

/// [id] is null for Favorites, which is not a stored playlist.
typedef _PlaylistHit = ({
  String? id,
  String name,
  List<Song> songs,
  bool automatic,
});

/// One answer, grouped for display.
class _SearchView {
  List<_PlaylistHit> playlists = const [];
  final List<SearchResult> songs;
  final List<_ArtistGroup> artists;
  final List<_AlbumGroup> albums;

  _SearchView({
    this.songs = const [],
    this.artists = const [],
    this.albums = const [],
  });

  bool get isEmpty =>
      playlists.isEmpty && songs.isEmpty && artists.isEmpty && albums.isEmpty;

  late final List<Song> songScope = [for (final r in songs) r.song];
}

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
