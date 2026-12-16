import 'dart:io';
import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../components/ambient_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../models/song.dart';
import '../../models/shuffle_config.dart';
import '../../providers/artist_album_art_provider.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../providers/user_data_provider.dart';
import '../../services/audio_player_manager.dart';
import '../../services/library_logic.dart';
import '../widgets/folder_options_menu.dart';
import '../widgets/collection_cover.dart';
import '../widgets/header_shuffle_button.dart';
import '../widgets/song_list_item.dart';
import '../widgets/sort_menu.dart';
import '../widgets/duration_display.dart';
import '../components/app_feedback.dart';
import '../components/app_list_row.dart';
import '../components/app_media_card.dart';
import '../components/app_screen_header.dart';
import '../components/app_surface.dart';
import '../components/scroll_chrome.dart';
import '../components/app_segmented_tabs.dart';
import '../components/app_sheet.dart';
import '../routes/app_page_route.dart';
import '../tokens/app_tokens.dart';
import 'song_list_screen.dart';
import 'merged_songs_screen.dart';
import 'select_songs_screen.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';
import '../utils/wide_layout.dart';
import '../components/wide_track_table.dart';
import '../components/animated_removal.dart';
import '../motion/motion.dart';
import '../../domain/models/play_source.dart';

/// Gives the library tab its own navigator, so artist, album, playlist and
/// folder drill-downs push inside the tab and the shell's dock stays on top.
class LibraryTabNavigator extends StatefulWidget {
  final ScrollController? scrollController;

  const LibraryTabNavigator({super.key, this.scrollController});

  @override
  State<LibraryTabNavigator> createState() => _LibraryTabNavigatorState();
}

class _LibraryTabNavigatorState extends State<LibraryTabNavigator> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final _StackChangeObserver _observer =
      _StackChangeObserver(_onStackChanged);
  bool _hasInnerRoutes = false;

  void _onStackChanged() {
    final hasInnerRoutes = _navigatorKey.currentState?.canPop() ?? false;
    if (hasInnerRoutes != _hasInnerRoutes && mounted) {
      setState(() => _hasInnerRoutes = hasInnerRoutes);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_hasInnerRoutes,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _navigatorKey.currentState?.maybePop();
      },
      child: LibraryTabScope(
        child: Navigator(
          key: _navigatorKey,
          observers: [_observer],
          onGenerateRoute: (_) => AppPageRoute<void>(
            builder: (_) =>
                LibraryScreen(scrollController: widget.scrollController),
          ),
        ),
      ),
    );
  }
}

class _StackChangeObserver extends NavigatorObserver {
  _StackChangeObserver(this.onChanged);

  final VoidCallback onChanged;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();
}

class LibraryScreen extends ConsumerStatefulWidget {
  final String? relativePath;
  final ScrollController? scrollController;
  final int initialTabIndex;

  const LibraryScreen({
    super.key,
    this.relativePath,
    this.scrollController,
    this.initialTabIndex = 0,
  });

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen>
    with ScrollChromeMixin {
  final TextEditingController _filterController = TextEditingController();
  String _filter = '';

  /// Collection shown in the wide tracks table: null is All, otherwise
  /// [_favoritesKey], [_onlineKey] or a playlist id.
  String? _collection;

  _FolderContentCache? _folderContentCache;
  static const String _favoritesKey = '__favorites__';
  static const String _onlineKey = '__online__';

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final songsAsyncValue = ref.watch(songsProvider);
    final rootPathAsync = ref.watch(libraryRootPathProvider);
    final userData = ref.watch(userDataProvider);
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final settings = ref.watch(settingsProvider);
    final sortOrder = settings.sortOrder;
    final shuffleConfig = audioManager.shuffleStateNotifier.value.config;
    final playCounts = ref.watch(playCountsProvider);
    final lastPlayedAsync = ref.watch(lastPlayedTimestampsProvider);
    final lastPlayedTimestamps = lastPlayedAsync.asData?.value ?? const {};
    final isRoot = widget.relativePath == null;

    // The folder tab needs both the library and the folder it is rooted at, so
    // it stays on the loading state until both are known — never on an "empty"
    // one that reads as "you have no music".
    Widget buildFolderTab() {
      return songsAsyncValue.when(
        data: (allSongs) => rootPathAsync.when(
          data: (musicRoot) {
            if (musicRoot == null) {
              return AppEmptyState(
                icon: AppIcons.folderOff,
                title: context.l10n.libraryNoMusicFolderTitle,
                message: context.l10n.libraryNoMusicFolderMessage,
              );
            }
            return _buildFolderView(
              context,
              musicRoot,
              allSongs,
              userData,
              audioManager,
              sortOrder,
              shuffleConfig,
              lastPlayedTimestamps,
              playCounts,
            );
          },
          loading: () => const AppLoading(),
          error: (e, s) => AppEmptyState(
            icon: AppIcons.error,
            title: context.l10n.libraryFolderErrorTitle,
            message: '$e',
            tone: AppTone.danger,
          ),
        ),
        loading: () => const AppLoading(),
        error: (e, s) => AppEmptyState(
          icon: AppIcons.error,
          title: isRoot
              ? context.l10n.libraryLoadErrorTitle
              : context.l10n.libraryOpenFolderErrorTitle,
          message: '$e',
          tone: AppTone.danger,
        ),
      );
    }

    if (!isRoot) {
      // Sub-folder screens own their own scaffold once content is available;
      // until then they still need chrome to hang the loading state on.
      final hasContent = songsAsyncValue.hasValue &&
          rootPathAsync.hasValue &&
          rootPathAsync.value != null;
      if (hasContent) return buildFolderTab();

      return AmbientScaffold(
        appBar:
            AppTopBar(title: widget.relativePath ?? context.l10n.libraryTitle),
        body: buildFolderTab(),
      );
    }

    final navIntent = ref.watch(libraryNavigationProvider);
    final initialTabIndex =
        (navIntent?.subTabIndex ?? widget.initialTabIndex).clamp(0, 2);

    return DefaultTabController(
      length: 3,
      initialIndex: initialTabIndex,
      child: Consumer(
        builder: (context, ref, _) {
          ref.listen(libraryNavigationProvider, (previous, next) {
            if (next == null) return;
            final controller = DefaultTabController.of(context);
            if (controller.index != next.subTabIndex) {
              controller.animateTo(next.subTabIndex);
            }
          });

          return Scaffold(
            backgroundColor: Colors.transparent,
            body: NestedScrollView(
              controller: widget.scrollController,
              // Required for the header's snap to work over the tab body —
              // without it the outer scroll won't float the sliver back in.
              floatHeaderSlivers: true,
              headerSliverBuilder: (context, innerBoxIsScrolled) {
                // Desktop keeps its toolbar pinned: the tabs and sort actions
                // stay put instead of snapping away mid-scroll.
                final wideHeader = WideLayout.isWide(context);
                return [
                  AppSliverHeader(
                    title: context.l10n.libraryTitle,
                    isScrolled: innerBoxIsScrolled,
                    floating: !wideHeader,
                    snap: !wideHeader,
                    pinned: wideHeader,
                    actions: [
                      songsAsyncValue.when(
                        data: (songs) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SortMenu(),
                            HeaderShuffleButton(
                              tooltip: context.l10n.actionShuffleAll,
                              onShufflePressed: () {
                                if (songs.isNotEmpty) {
                                  audioManager.shuffleAndPlay(songs);
                                }
                              },
                              onShuffleAfterSong: () {
                                if (songs.isNotEmpty) {
                                  audioManager.shuffleAfterCurrentSong(songs);
                                }
                              },
                              onShuffleAfterQueue: () {
                                if (songs.isNotEmpty) {
                                  audioManager.shuffleAfterCurrentQueue(songs);
                                }
                              },
                            ),
                          ],
                        ),
                        loading: () => const SizedBox.shrink(),
                        error: (_, __) => const SizedBox.shrink(),
                      ),
                    ],
                    bottom: AppSegmentedTabs(
                      controller: DefaultTabController.of(context),
                      labels: [
                        context.l10n.libraryFoldersTab,
                        context.l10n.searchFilterArtists,
                        context.l10n.gradientDetailAlbums,
                      ],
                      accent: AppTokens.accentOf(context, ref),
                    ),
                  ),
                ];
              },
              body: songsAsyncValue.when(
                data: (allSongs) => TabBarView(
                  children: [
                    buildFolderTab(),
                    _buildArtistsView(context, allSongs),
                    _buildAlbumsView(context, allSongs),
                  ],
                ),
                loading: () => const AppLoading(),
                error: (e, s) => AppEmptyState(
                  icon: AppIcons.error,
                  title: context.l10n.libraryLoadErrorTitle,
                  message: '$e',
                  tone: AppTone.danger,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFolderView(
    BuildContext context,
    String musicRoot,
    List<Song> allSongs,
    UserDataState userData,
    AudioPlayerManager audioManager,
    SongSortOrder sortOrder,
    ShuffleConfig shuffleConfig,
    Map<String, double> lastPlayedTimestamps,
    Map<String, int> playCounts,
  ) {
    final currentFullPath = widget.relativePath == null
        ? musicRoot
        : p.join(musicRoot, widget.relativePath);

    final songsByFilename = ref.watch(songsByFilenameProvider);
    final playlists =
        userData.playlists.where((p) => !p.isRecommendation).toList();
    final affinities = ref.watch(songAffinitiesProvider).asData?.value;
    final tasteSnapshot = ref.watch(tasteSnapshotProvider).asData?.value;
    final contentKey = (
      allSongs,
      sortOrder,
      shuffleConfig,
      playCounts,
      lastPlayedTimestamps,
      affinities,
      tasteSnapshot,
      songsByFilename,
      userData.favorites,
      userData.suggestLess,
      userData.playlists,
      currentFullPath,
    );
    _FolderContentCache cache;
    final cached = _folderContentCache;
    if (cached == null || cached.key != contentKey) {
      cache = _FolderContentCache(
        contentKey,
        content: LibraryLogic.getFolderContent(
          allSongs: allSongs,
          currentFullPath: currentFullPath,
          sortOrder: sortOrder,
          userData: userData,
          shuffleConfig: shuffleConfig,
          playCounts: playCounts,
          lastPlayedTimestamps: lastPlayedTimestamps,
          affinities: affinities,
          tasteSnapshot: tasteSnapshot,
        ),
        favorites: [
          for (final filename in userData.favorites)
            if (songsByFilename[filename] case final song?) song,
        ],
        onlineSongs: [
          for (final filename in userData.remoteLibraryFilenames)
            if (songsByFilename[filename] case final song?) song,
        ],
      );
      _folderContentCache = cache;
    } else {
      cache = cached;
    }
    final content = cache.content;

    final sortedSubFolders = content.subFolders;
    final immediateSongs = content.immediateSongs;
    final isRoot = widget.relativePath == null;
    final wideFolders = WideLayout.isWide(context);

    // Desktop-only inline filter. Narrow windows never show the field, so
    // `_filter` stays empty there and every list below is unfiltered.
    final query = _filter.trim().toLowerCase();
    bool matches(String text) =>
        query.isEmpty || text.toLowerCase().contains(query);
    final visiblePlaylists = query.isEmpty
        ? playlists
        : playlists.where((pl) => matches(pl.name)).toList();
    final visibleSubFolders = query.isEmpty
        ? sortedSubFolders
        : sortedSubFolders.where(matches).toList();
    final visibleSongs = query.isEmpty
        ? immediateSongs
        : immediateSongs
            .where((s) =>
                matches(s.title) || matches(s.artist) || matches(s.album))
            .toList();
    final inlineCollections = isRoot && wideFolders;
    List<Song> songsOfPlaylist(String id) {
      final playlist = playlists.where((pl) => pl.id == id).firstOrNull;
      if (playlist == null) return const [];
      return playlist.songs
          .map((item) => songsByFilename[item.songFilename])
          .whereType<Song>()
          .toList();
    }

    final onlineSongs = cache.onlineSongs;

    final List<Song> tableSource = !inlineCollections || _collection == null
        ? immediateSongs
        : _collection == _favoritesKey
            ? cache.favorites
            : _collection == _onlineKey
                ? onlineSongs
                : songsOfPlaylist(_collection!);
    final tableSongs = query.isEmpty
        ? tableSource
        : tableSource
            .where((s) =>
                matches(s.title) || matches(s.artist) || matches(s.album))
            .toList();
    void selectCollection(String? key) => setState(() => _collection = key);
    final showFavorites =
        isRoot && (query.isEmpty || 'favorites'.contains(query));
    // Kept while it is the open collection even if the last track was just
    // removed, so the folder does not vanish from under the selection.
    final showOnline = isRoot &&
        (onlineSongs.isNotEmpty || _collection == _onlineKey) &&
        (query.isEmpty || 'youtube'.contains(query));
    final showMerged =
        isRoot && (query.isEmpty || 'merged songs'.contains(query));

    Widget folderIndexBuilder(BuildContext context, int index) {
      int cursor = index;

      // 1. Favorites Folder (at root only)
      if (showFavorites) {
        if (cursor == 0) {
          final favSongs = cache.favorites;

          return _desktopRow(
            child: AppListRow(
              leading: const AppRowIcon(
                icon: AppIcons.favorite,
                color: AppTokens.danger,
              ),
              title: context.l10n.libraryFavorites,
              subtitleWidget: CollectionDurationDisplay(
                songs: favSongs,
                showSongCount: true,
                compact: true,
              ),
              isActive: inlineCollections && _collection == _favoritesKey,
              onTap: () {
                if (inlineCollections) {
                  selectCollection(_favoritesKey);
                  return;
                }
                context.pushApp(
                  SongListScreen(
                    title: context.l10n.libraryFavorites,
                    songs: favSongs,
                  ),
                );
              },
            ),
          );
        }
        cursor -= 1;
      }

      // 2. Streamed tracks saved to the library (at root only)
      if (showOnline) {
        if (cursor == 0) {
          return _desktopRow(
            child: AppListRow(
              leading: AppRowIcon(
                icon: AppIcons.collectionsBookmark,
                color: AppTokens.accentOf(context, ref),
              ),
              title: context.l10n.onlineTab,
              subtitleWidget: CollectionDurationDisplay(
                songs: onlineSongs,
                showSongCount: true,
                compact: true,
              ),
              isActive: inlineCollections && _collection == _onlineKey,
              onTap: () {
                if (inlineCollections) {
                  selectCollection(_onlineKey);
                  return;
                }
                context.pushApp(
                  SongListScreen(
                    title: context.l10n.onlineTab,
                    songs: onlineSongs,
                  ),
                );
              },
            ),
          );
        }
        cursor -= 1;
      }

      // 3. Merged Songs Folder (at root only)
      if (showMerged) {
        if (cursor == 0) {
          final mergedCount = userData.mergedGroups.length;

          return _desktopRow(
            child: AppListRow(
              leading: AppRowIcon(
                icon: AppIcons.merge,
                color: AppTokens.accentOf(context, ref),
              ),
              title: context.l10n.mergedTitle,
              subtitle: context.l10n.libraryMergedGroupsCount(mergedCount),
              trailing: IconButton(
                icon: const AppIcon(AppIcons.add),
                tooltip: context.l10n.libraryCreateMergeGroupTooltip,
                onPressed: () async {
                  final result = await context.pushApp<Map<String, dynamic>>(
                    SelectSongsScreen(
                      songs: allSongs,
                      title: context.l10n.songListSelectSongsToMerge,
                    ),
                  );
                  if (result != null && context.mounted) {
                    final selected = result['filenames'] as List<String>;
                    final priority = result['priority'] as String?;
                    if (selected.length >= 2) {
                      try {
                        await ref
                            .read(userDataProvider.notifier)
                            .createMergedGroup(selected,
                                priorityFilename: priority);
                        if (context.mounted) {
                          appSnack(
                            context,
                            context.l10n.songListMergedSongs(selected.length),
                            tone: AppTone.success,
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          appSnack(context, '$e', tone: AppTone.danger);
                        }
                      }
                    }
                  }
                },
              ),
              onTap: () {
                context.pushApp(const MergedSongsScreen());
              },
            ),
          );
        }
        cursor -= 1;
      }

      // 3. Playlists (at root only)
      if (isRoot) {
        if (cursor < visiblePlaylists.length) {
          final playlist = visiblePlaylists[cursor];
          final playlistSongs = songsOfPlaylist(playlist.id);
          void showPlaylistOptions() {
            showAppSheet(
              context,
              title: playlist.name,
              builder: (sheetContext) => AppSheetAction(
                icon: AppIcons.delete,
                label: context.l10n.libraryDeletePlaylist,
                isDanger: true,
                onTap: () {
                  Navigator.pop(sheetContext);
                  final notifier = ref.read(userDataProvider.notifier);
                  AnimatedRemoval.run(
                    playlist.id,
                    () => notifier.deletePlaylist(playlist.id),
                  );
                },
              ),
            );
          }

          return RemovableEntry(
            key: ValueKey<String>('playlist_${playlist.id}'),
            id: playlist.id,
            child: _desktopRow(
              onSecondaryTap: showPlaylistOptions,
              child: AppListRow(
                leading: AppRowArt(
                  child: CollectionCover(songs: playlistSongs),
                ),
                title: playlist.name,
                subtitleWidget: CollectionDurationDisplay(
                  songs: playlistSongs,
                  showSongCount: true,
                  compact: true,
                ),
                trailing: IconButton(
                  icon: const AppIcon(AppIcons.moreVert),
                  tooltip: context.l10n.libraryPlaylistOptions,
                  onPressed: showPlaylistOptions,
                ),
                isActive: inlineCollections && _collection == playlist.id,
                onTap: () {
                  if (inlineCollections) {
                    selectCollection(playlist.id);
                    return;
                  }
                  context.pushApp(
                    SongListScreen(
                      title: playlist.name,
                      songs: playlistSongs,
                      playlistId: playlist.id,
                    ),
                  );
                },
              ),
            ),
          );
        }
        cursor -= visiblePlaylists.length;
      }

      if (cursor < visibleSubFolders.length) {
        final folderName = visibleSubFolders[cursor];
        final folderRelativePath = widget.relativePath == null
            ? folderName
            : p.join(widget.relativePath!, folderName);
        final folderSongs = content.subFolderSongs[folderName] ?? [];
        void showFolderOptions() {
          // Absolute, because the tree root is not necessarily the
          // first configured music folder any more.
          showFolderOptionsMenu(
              context, ref, folderName, p.join(currentFullPath, folderName));
        }

        return _desktopRow(
          onSecondaryTap: showFolderOptions,
          child: AppListRow(
            leading: AppRowArt(child: CollectionCover(songs: folderSongs)),
            title: folderName,
            subtitleWidget: CollectionDurationDisplay(
              songs: folderSongs,
              showSongCount: true,
              compact: true,
            ),
            trailing: IconButton(
              icon: const AppIcon(AppIcons.moreVert),
              tooltip: context.l10n.libraryFolderOptions,
              onPressed: showFolderOptions,
            ),
            onTap: () {
              context.pushApp(LibraryScreen(relativePath: folderRelativePath));
            },
          ),
        );
      }

      final songIndex = cursor - visibleSubFolders.length;
      final song = visibleSongs[songIndex];

      return _desktopRow(
        child: SongListItem(
          song: song,
          heroTagPrefix: 'library_${widget.relativePath ?? 'root'}',
          selectionScope: visibleSongs,
          onTap: () {
            audioManager.playSong(song,
                contextQueue: visibleSongs, origin: PlayOrigin.folder);
          },
        ),
      );
    }

    final itemCount = (isRoot
            ? ((showFavorites ? 1 : 0) +
                (showOnline ? 1 : 0) +
                (showMerged ? 1 : 0) +
                visiblePlaylists.length)
            : 0) +
        visibleSubFolders.length +
        visibleSongs.length;

    if (isRoot) {
      if (wideFolders) {
        final collectionCount = (showFavorites ? 1 : 0) +
            (showOnline ? 1 : 0) +
            (showMerged ? 1 : 0) +
            visiblePlaylists.length +
            visibleSubFolders.length;
        if (itemCount == 0) {
          return WideContentCenter(
            child: Column(
              children: [
                _wideToolbar(context.l10n.libraryFilterAllHint),
                Expanded(
                  child: query.isEmpty
                      ? const SizedBox.shrink()
                      : AppEmptyState(
                          icon: AppIcons.searchOff,
                          title: context.l10n.libraryNoMatchesTitle,
                          message: context.l10n
                              .libraryNoMatchesMessage(_filter.trim()),
                        ),
                ),
              ],
            ),
          );
        }
        return WideContentCenter(
          child: Column(
            children: [
              _wideToolbar(
                context.l10n.libraryFilterAllHint,
                trailing: context.l10n.libraryTrackCount(tableSongs.length),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.s4,
                    0,
                    AppTokens.s4,
                    0,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 300,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: handleScrollNotification,
                          child: ListView.builder(
                            physics: const MotionScrollPhysics(),
                            padding: const EdgeInsets.only(
                              bottom: AppTokens.scrollBottomInset,
                            ),
                            itemCount: collectionCount + 1,
                            itemBuilder: (context, index) {
                              return index > 0
                                  ? folderIndexBuilder(context, index - 1)
                                  : _desktopRow(
                                      child: AppListRow(
                                        leading: AppRowIcon(
                                          icon: AppIcons.library,
                                          color:
                                              AppTokens.accentOf(context, ref),
                                        ),
                                        title: context.l10n.libraryAll,
                                        subtitle: context.l10n
                                            .libraryTrackCount(
                                                immediateSongs.length),
                                        isActive: _collection == null,
                                        onTap: () => selectCollection(null),
                                      ),
                                    );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: AppTokens.s5),
                      Expanded(
                        child: NotificationListener<ScrollNotification>(
                          onNotification: handleScrollNotification,
                          child: CustomScrollView(
                            physics: const MotionScrollPhysics(),
                            slivers: [
                              const SliverToBoxAdapter(
                                child: WideTrackTableHeader(showAlbum: true),
                              ),
                              SliverList(
                                delegate: SliverChildBuilderDelegate(
                                  (context, index) {
                                    final song = tableSongs[index];
                                    return WideTrackRow(
                                      song: song,
                                      heroTagPrefix:
                                          'library_${widget.relativePath ?? 'root'}',
                                      showAlbum: true,
                                      selectionScope: tableSongs,
                                      onTap: () => audioManager.playSong(
                                        song,
                                        contextQueue: tableSongs,
                                        origin: PlayOrigin.folder,
                                      ),
                                    );
                                  },
                                  childCount: tableSongs.length,
                                ),
                              ),
                              const SliverPadding(
                                padding: EdgeInsets.only(
                                  bottom: AppTokens.scrollBottomInset,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      }
      return NotificationListener<ScrollNotification>(
        onNotification: handleScrollNotification,
        child: WideContentCenter(
          child: ListView.builder(
            itemCount: itemCount,
            padding: const EdgeInsets.only(
              bottom: AppTokens.scrollBottomInset,
            ),
            itemBuilder: folderIndexBuilder,
          ),
        ),
      );
    } else {
      return AmbientScaffold(
        body: NotificationListener<ScrollNotification>(
          onNotification: handleScrollNotification,
          child: WideContentCenter(
            child: CustomScrollView(
              physics: const MotionScrollPhysics(),
              slivers: [
                AppSliverHeader(
                  title: widget.relativePath ?? context.l10n.libraryTitle,
                  isScrolled: isScrolled,
                  large: false,
                  floating: !wideFolders,
                  snap: !wideFolders,
                  pinned: wideFolders,
                  actions: [
                    const SortMenu(),
                    if (content.allSongsInFolder.isNotEmpty)
                      IconButton(
                        icon: const AppIcon(AppIcons.shuffle),
                        tooltip: context.l10n.libraryShuffleFolderTooltip,
                        onPressed: () => audioManager.shuffleAndPlay(
                          content.allSongsInFolder,
                          saveSnapshot: false,
                          origin: PlayOrigin.folder,
                        ),
                      ),
                  ],
                ),
                if (wideFolders) ...[
                  SliverToBoxAdapter(child: _breadcrumbBar()),
                  SliverToBoxAdapter(
                    child: _wideToolbar(
                      context.l10n.libraryFilterSongsHint,
                      trailing:
                          context.l10n.libraryTrackCount(visibleSongs.length),
                    ),
                  ),
                  if (itemCount == 0)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: query.isEmpty
                          ? const SizedBox.shrink()
                          : AppEmptyState(
                              icon: AppIcons.searchOff,
                              title: context.l10n.libraryNoMatchesTitle,
                              message: context.l10n
                                  .libraryFolderNoMatchesMessage(
                                      _filter.trim()),
                            ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        AppTokens.s4,
                        0,
                        AppTokens.s4,
                        AppTokens.scrollBottomInset,
                      ),
                      sliver: SliverCrossAxisGroup(
                        slivers: [
                          if (visibleSubFolders.isNotEmpty)
                            SliverConstrainedCrossAxis(
                              maxExtent: 280,
                              sliver: SliverPadding(
                                padding:
                                    const EdgeInsets.only(right: AppTokens.s5),
                                sliver: SliverList(
                                  delegate: SliverChildBuilderDelegate(
                                    (context, index) =>
                                        folderIndexBuilder(context, index),
                                    childCount: visibleSubFolders.length,
                                  ),
                                ),
                              ),
                            ),
                          SliverCrossAxisExpanded(
                            flex: 1,
                            sliver: SliverMainAxisGroup(
                              slivers: [
                                const SliverToBoxAdapter(
                                  child: WideTrackTableHeader(showAlbum: true),
                                ),
                                SliverList(
                                  delegate: SliverChildBuilderDelegate(
                                    (context, index) {
                                      final song = visibleSongs[index];
                                      return WideTrackRow(
                                        song: song,
                                        heroTagPrefix:
                                            'library_${widget.relativePath ?? 'root'}',
                                        showAlbum: true,
                                        selectionScope: visibleSongs,
                                        onTap: () => audioManager.playSong(
                                          song,
                                          contextQueue: visibleSongs,
                                          origin: PlayOrigin.folder,
                                        ),
                                      );
                                    },
                                    childCount: visibleSongs.length,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ] else ...[
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => folderIndexBuilder(context, index),
                      childCount: itemCount,
                    ),
                  ),
                  const SliverPadding(
                    padding:
                        EdgeInsets.only(bottom: AppTokens.scrollBottomInset),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
  }

  /// Desktop-only inline filter pill. Same vocabulary as the settings
  /// search field, so it reads as one app on wide windows.
  Widget _filterBar(String hint) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.s4,
        AppTokens.s2,
        AppTokens.s4,
        AppTokens.s2,
      ),
      child: AppSurface(
        depth: AppDepth.well,
        borderRadius: AppTokens.brPill,
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.s4),
        child: Row(
          children: [
            const AppIcon(
              AppIcons.search,
              size: AppTokens.iconSm,
              color: AppTokens.fgTertiary,
            ),
            const SizedBox(width: AppTokens.s3),
            Expanded(
              child: TextField(
                controller: _filterController,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: hint,
                  hintStyle: AppTokens.rowSubtitle(context),
                ),
                style: AppTokens.rowTitle(context),
                onChanged: (value) => setState(() => _filter = value),
              ),
            ),
            if (_filter.isNotEmpty)
              IconButton(
                icon: const AppIcon(AppIcons.close, size: AppTokens.iconSm),
                tooltip: context.l10n.actionClear,
                onPressed: () {
                  _filterController.clear();
                  setState(() => _filter = '');
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Wide toolbar: left-aligned filter plus track count, so the browse
  /// panes read as one desktop layout instead of a stretched phone list.
  Widget _wideToolbar(String hint, {String? trailing}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.s4,
        AppTokens.s2,
        AppTokens.s4,
        AppTokens.s2,
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: AppSurface(
                  depth: AppDepth.well,
                  borderRadius: AppTokens.brPill,
                  padding: const EdgeInsets.symmetric(horizontal: AppTokens.s4),
                  child: Row(
                    children: [
                      const AppIcon(
                        AppIcons.search,
                        size: AppTokens.iconSm,
                        color: AppTokens.fgTertiary,
                      ),
                      const SizedBox(width: AppTokens.s3),
                      Expanded(
                        child: TextField(
                          controller: _filterController,
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: hint,
                            hintStyle: AppTokens.rowSubtitle(context),
                          ),
                          style: AppTokens.rowTitle(context),
                          onChanged: (value) => setState(() => _filter = value),
                        ),
                      ),
                      if (_filter.isNotEmpty)
                        IconButton(
                          icon: const AppIcon(AppIcons.close,
                              size: AppTokens.iconSm),
                          tooltip: context.l10n.actionClear,
                          onPressed: () {
                            _filterController.clear();
                            setState(() => _filter = '');
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppTokens.s3),
            Text(
              trailing,
              style: AppTokens.meta(context).copyWith(
                color: AppTokens.fgTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Desktop-only breadcrumb for pushed sub-folders: each crumb pops back
  /// to its level instead of forcing repeated back gestures.
  Widget _breadcrumbBar() {
    final relative = widget.relativePath;
    if (relative == null || relative.isEmpty) {
      return const SizedBox.shrink();
    }
    final segments = p.split(relative);
    final crumbs = [context.l10n.libraryTitle, ...segments];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.s4,
        AppTokens.s2,
        AppTokens.s4,
        0,
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (var i = 0; i < crumbs.length; i++) ...[
            if (i > 0) ...[
              const AppIcon(
                AppIcons.chevronRight,
                size: AppTokens.iconSm,
                color: AppTokens.fgTertiary,
              ),
              const SizedBox(width: AppTokens.s1),
            ],
            if (i < crumbs.length - 1)
              GestureDetector(
                onTap: () {
                  final nav = Navigator.of(context);
                  final pops = crumbs.length - 1 - i;
                  for (var k = 0; k < pops; k++) {
                    nav.pop();
                  }
                },
                child: Text(
                  crumbs[i],
                  style: AppTokens.rowSubtitle(context).copyWith(
                    color: AppTokens.accentOf(context, ref),
                  ),
                ),
              )
            else
              Text(crumbs[i], style: AppTokens.rowTitle(context)),
            if (i < crumbs.length - 1) const SizedBox(width: AppTokens.s1),
          ],
        ],
      ),
    );
  }

  /// Desktop pointer affordances: hover wash, click cursor and right-click
  /// where a menu exists. Narrow windows get the row untouched.
  Widget _desktopRow({required Widget child, VoidCallback? onSecondaryTap}) {
    if (!WideLayout.isWide(context)) return child;
    final hovered = _HoverWash(child: child);
    final secondary = onSecondaryTap;
    if (secondary == null) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: hovered,
      );
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTap: secondary,
        child: hovered,
      ),
    );
  }

  Widget _buildArtistsView(BuildContext context, List<Song> allSongs) {
    final artists = ref.watch(artistListProvider);
    final artistMap = ref.watch(artistMapProvider);

    return _buildCollectionGrid(
      keys: artists,
      songsFor: (artist) => artistMap[artist] ?? const [],
      subtitleFor: collectionSummary,
      emptyTitle: context.l10n.libraryNoArtistsTitle,
      isArtist: true,
    );
  }

  Widget _buildAlbumsView(BuildContext context, List<Song> allSongs) {
    final albums = ref.watch(albumListProvider);
    final albumMap = ref.watch(albumMapProvider);

    return _buildCollectionGrid(
      keys: albums,
      songsFor: (album) => albumMap[album] ?? const [],
      subtitleFor: (songs) =>
          '${context.l10n.artistLabel(songs.first.artist)} · ${collectionSummary(songs)}',
      emptyTitle: context.l10n.libraryNoAlbumsTitle,
      isAlbum: true,
    );
  }

  /// Shared card grid for artists and albums.
  Widget _buildCollectionGrid({
    required List<String> keys,
    required List<Song> Function(String) songsFor,
    required String Function(List<Song>) subtitleFor,
    required String emptyTitle,
    bool isArtist = false,
    bool isAlbum = false,
  }) {
    final wideGrid = WideLayout.isWide(context);
    final gridQuery = _filter.trim().toLowerCase();
    String titleFor(String key) =>
        isArtist ? context.l10n.artistLabel(key) : context.l10n.albumLabel(key);
    final entries = keys
        .where((key) =>
            gridQuery.isEmpty ||
            titleFor(key).toLowerCase().contains(gridQuery))
        .map((key) => (key: key, songs: songsFor(key)))
        .where((entry) => entry.songs.isNotEmpty)
        .toList();

    if (entries.isEmpty) {
      if (wideGrid && gridQuery.isNotEmpty) {
        return Column(
          children: [
            _filterBar(context.l10n.libraryFilterCollectionsHint),
            Expanded(
              child: AppEmptyState(
                icon: AppIcons.searchOff,
                title: context.l10n.libraryNoMatchesTitle,
                message: context.l10n
                    .libraryCollectionNoMatchesMessage(_filter.trim()),
              ),
            ),
          ],
        );
      }
      return AppEmptyState(
        icon: AppIcons.library,
        title: emptyTitle,
        message: context.l10n.libraryScanToFillMessage,
      );
    }

    final artState = ref.watch(artistAlbumArtProvider);
    final columns = WideLayout.gridColumns(context, base: wideGrid ? 4 : 2);

    Widget grid = GridView.builder(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.s4,
        AppTokens.s4,
        AppTokens.s4,
        AppTokens.scrollBottomInset,
      ),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        childAspectRatio: 0.78,
        crossAxisSpacing: AppTokens.s4,
        mainAxisSpacing: AppTokens.s4,
      ),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final String? artistName = isArtist
            ? entry.key
            : (entry.songs.isNotEmpty ? entry.songs.first.artist : null);
        final String? albumName = isAlbum ? entry.key : null;

        final cachedArt = isArtist
            ? artState.getArtistArt(artistName)
            : (isAlbum
                ? artState.getAlbumArt(albumName, artistName: artistName)
                : null);

        final Widget artworkWidget = (cachedArt != null && cachedArt.isNotEmpty)
            ? ClipRRect(
                borderRadius: AppTokens.brSm,
                child: Image.file(
                  File(cachedArt),
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  cacheWidth: 350,
                  cacheHeight: 350,
                  errorBuilder: (_, __, ___) =>
                      CollectionCover(songs: entry.songs),
                ),
              )
            : CollectionCover(songs: entry.songs);

        return AppMediaCard(
          expand: true,
          title: titleFor(entry.key),
          subtitle: subtitleFor(entry.songs),
          artwork: artworkWidget,
          onTap: () => context.pushApp(
            SongListScreen(
              title: titleFor(entry.key),
              songs: entry.songs,
              isArtist: isArtist,
              isAlbum: isAlbum,
              artistName: artistName,
              albumName: albumName,
            ),
          ),
        );
      },
    );

    if (wideGrid) {
      return Column(
        children: [
          _filterBar(context.l10n.libraryFilterCollectionsHint),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: handleScrollNotification,
              child: grid,
            ),
          ),
        ],
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: handleScrollNotification,
      child: grid,
    );
  }
}

class _FolderContentCache {
  final Object key;
  final LibraryFolderContent content;
  final List<Song> favorites;
  final List<Song> onlineSongs;

  const _FolderContentCache(
    this.key, {
    required this.content,
    required this.favorites,
    required this.onlineSongs,
  });
}

/// Desktop pointer wash for library rows: the token-blessed hovered surface
/// (`surface(2)`), so mouse users get the same feedback a finger gets.
class _HoverWash extends StatefulWidget {
  final Widget child;

  const _HoverWash({required this.child});

  @override
  State<_HoverWash> createState() => _HoverWashState();
}

class _HoverWashState extends State<_HoverWash> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedContainer(
        duration: AppTokens.dFast,
        curve: AppTokens.cStandard,
        decoration: BoxDecoration(
          color: _hovering ? AppTokens.surface(2) : Colors.transparent,
          borderRadius: AppTokens.brMd,
        ),
        child: widget.child,
      ),
    );
  }
}
