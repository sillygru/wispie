// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/l10n.dart';
import '../widgets/album_art_image.dart';
import '../widgets/song_list_item.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../services/storage_service.dart';
import '../../models/song.dart';
import '../../models/queue_snapshot.dart';
import '../../services/audio_player_manager.dart';
import '../../providers/queue_history_provider.dart';
import '../../providers/recent_albums_provider.dart';
import '../../providers/sorted_songs_provider.dart';
import '../../providers/mixed_playlists_provider.dart';
import '../../models/playlist.dart';
import 'song_list_screen.dart';
import '../widgets/collection_cover.dart';
import '../widgets/sort_menu.dart';
import 'search_screen.dart';
import 'unified_player_screen.dart';
import '../routes/app_page_route.dart';
import '../player_panel/player_panel.dart';
import '../components/cover_mosaic.dart';
import '../components/app_dialog.dart';
import '../components/app_feedback.dart';
import '../components/app_media_card.dart';
import '../components/app_pull_to_refresh.dart';
import '../components/player_track_row.dart';
import '../components/queue_cover_mosaic.dart';
import '../components/app_screen_header.dart';
import '../components/scroll_chrome.dart';
import '../components/app_section_header.dart';
import '../components/app_sheet.dart';
import '../components/app_surface.dart';
import '../motion/motion.dart';
import '../tokens/app_tokens.dart';
import '../components/app_icon.dart';
import '../widgets/header_shuffle_button.dart';
import '../tokens/app_icons.dart';
import '../utils/wide_layout.dart';
import '../../domain/models/play_source.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final ScrollController? scrollController;

  const HomeScreen({super.key, this.scrollController});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with ScrollChromeMixin {
  static const double _cardSize = 148;
  static const double _queueCardSize = 116;
  static const int _weekAlbums = 9;
  static const int _earlierAlbums = 6;
  static const double _queueSheetListHeight = 360;

  /// Local to the home library list so the default is most played without
  /// changing the sort used by the Library tab.
  SongSortOrder _homeSort = SongSortOrder.playCount;

  double _computeMediaCarouselHeight(
    BuildContext context,
    double cardSize, {
    int subtitleMaxLines = 2,
  }) {
    final textScaler =
        MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25);
    final titleHeight = textScaler.scale(22);
    final subtitleHeight = textScaler.scale(18.0 * subtitleMaxLines);
    return cardSize + AppTokens.s3 + titleHeight + 2 + subtitleHeight;
  }

  Future<void> _selectMusicFolder() async {
    final storage = ref.read(storageServiceProvider);
    final Map<String, String>? selection;
    try {
      selection = await storage.pickMusicFolder(context);
    } on FolderPickerUnavailable catch (e) {
      if (mounted) {
        appSnack(context, e.userFacingHint, tone: AppTone.danger);
      }
      return;
    }
    // Null means the user cancelled the native dialog — stay silent.
    if (selection == null) return;
    final selectedPath = selection['path'] ?? '';
    if (selectedPath.isEmpty) {
      if (mounted) {
        appSnack(context, context.l10n.setupUnableToAccessFolder,
            tone: AppTone.danger);
      }
      return;
    }

    await storage.addMusicFolder(
      selectedPath,
      selection['treeUri'],
      iosBookmarkId: selection['iosBookmarkId'],
      platform: selection['platform'],
    );
    ref.invalidate(musicFoldersProvider);
    ref.invalidate(songsProvider);
  }

  // ------------------------------------------------------------------ tiles

  Widget _albumsSection({
    required String label,
    required List<RecentAlbum> albums,
    required int shown,
    required AudioPlayerManager audioManager,
    bool featured = false,
  }) {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionHeader(
            label: label,
            large: true,
            detail: context.l10n.libraryAlbumCount(albums.length),
            trailing: IconButton(
              tooltip: context.l10n.homeShuffleAlbums,
              icon: const Icon(Icons.play_arrow_rounded, size: 28),
              onPressed: () => audioManager.shuffleAndPlay(
                [for (final album in albums) ...album.songs],
                origin: PlayOrigin.home,
              ),
            ),
          ),
          CoverMosaic(
            featured: featured,
            items: [
              for (final album in albums.take(shown))
                MosaicItem.album(
                  context,
                  name: album.name,
                  songs: album.songs,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuickPickTile(
    Song song,
    AudioPlayerManager audioManager,
    List<Song> contextQueue,
  ) {
    return AppSurface(
      padding: EdgeInsets.zero,
      borderRadius: AppTokens.brSm,
      onTap: () => audioManager.playSong(
        song,
        contextQueue: contextQueue,
        playlistId: audioManager.currentPlaylistId,
        origin: PlayOrigin.home,
      ),
      child: Row(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(AppTokens.rSm),
              ),
              child: AlbumArtImage(
                url: song.coverUrl ?? '',
                filename: song.filename,
                fit: BoxFit.cover,
                memCacheWidth: 120,
                memCacheHeight: 120,
              ),
            ),
          ),
          const SizedBox(width: AppTokens.s3),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.cardTitle(context),
                ),
                const SizedBox(height: 2),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.meta(context),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.s2),
        ],
      ),
    );
  }

  Widget _buildAutoPlaylistCard(
    Playlist playlist,
    AudioPlayerManager audioManager,
    WidgetRef ref,
  ) {
    final userData = ref.watch(userDataProvider);
    // Streamed tracks resolve from their own table, so a mix of imported
    // YouTube playlists and local music shows up whole.
    final byFilename = ref.watch(songsByFilenameProvider);
    final isPinned =
        userData.recommendationPreferences[playlist.id]?.isPinned ?? false;

    final playlistSongs = <Song>[
      for (final ps in playlist.songs)
        if (byFilename[ps.songFilename] case final song?) song,
    ];

    if (playlistSongs.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(right: AppTokens.s3),
      child: AppMediaCard(
        size: _cardSize,
        title: playlist.name,
        subtitle: playlist.description,
        artwork: CollectionCover(
          songs: playlistSongs,
          size: _cardSize,
          collage: true,
        ),
        badge: isPinned
            ? AppIcon(
                AppIcons.pushPin,
                size: 14,
                color: AppTokens.accentOf(context, ref),
              )
            : null,
        onTap: () => context.pushApp(
          SongListScreen(
            title: playlist.name,
            songs: playlistSongs,
            playlistId: playlist.id,
          ),
        ),
        onLongPress: () => _showMixOptions(
          context,
          ref,
          playlist.id,
          playlist.name,
          playlist.description,
          playlistSongs,
          isPinned,
        ),
      ),
    );
  }

  /// A user playlist, including ones imported from YouTube.
  Widget _buildPlaylistCard(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) {
    final byFilename = ref.watch(songsByFilenameProvider);
    final playlistSongs = <Song>[
      for (final ps in playlist.songs)
        if (byFilename[ps.songFilename] case final song?) song,
    ];
    if (playlistSongs.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(right: AppTokens.s3),
      child: AppMediaCard(
        size: _cardSize,
        title: playlist.name,
        subtitle: context.l10n.libraryTrackCount(playlistSongs.length),
        artwork: CollectionCover(
          songs: playlistSongs,
          size: _cardSize,
          collage: true,
        ),
        onTap: () => context.pushApp(
          SongListScreen(
            title: playlist.name,
            songs: playlistSongs,
            playlistId: playlist.id,
          ),
        ),
      ),
    );
  }

  Widget _buildQueueCard(
    BuildContext context,
    WidgetRef ref,
    QueueSnapshot snapshot,
    AudioPlayerManager audioManager,
  ) {
    final trackCount = snapshot.songFilenames.length;

    return Padding(
      padding: const EdgeInsets.only(right: AppTokens.s3),
      child: AppMediaCard(
        size: _queueCardSize,
        title: snapshot.timestampLabel,
        subtitle: context.l10n.homeQueueCardSubtitle(
          snapshot.displayDate,
          trackCount,
        ),
        artwork: QueueCoverMosaic(
          songs:
              _queueSnapshotSongs(ref.watch(songsByFilenameProvider), snapshot),
          accent: AppTokens.accentOf(context, ref),
          seed: snapshot.id,
          size: _queueCardSize,
        ),
        onTap: () => _showQueueApplySheet(context, ref, snapshot, audioManager),
      ),
    );
  }

  // ----------------------------------------------------------------- sheets

  void _showQueueApplySheet(
    BuildContext context,
    WidgetRef ref,
    QueueSnapshot snapshot,
    AudioPlayerManager audioManager,
  ) {
    showAppSheet(
      context,
      title: snapshot.timestampLabel,
      builder: (sheetContext) => Consumer(
        builder: (ctx, innerRef, _) {
          final songsAsync =
              innerRef.watch(queueSnapshotSongsProvider(snapshot.id));

          return songsAsync.when(
            loading: () => const SizedBox(height: 120, child: AppLoading()),
            error: (_, __) => const SizedBox(height: 80),
            data: (songs) => Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.gutter,
                0,
                AppTokens.gutter,
                AppTokens.s4,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (WideLayout.isWide(ctx)) ...[
                    SizedBox(
                      height: _queueSheetListHeight,
                      child: ListView.builder(
                        itemCount: songs.length,
                        itemBuilder: (_, i) => PlayerTrackRow(
                          song: songs[i],
                          accent: AppTokens.accentOf(ctx, innerRef),
                          index: i,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTokens.s4),
                  ],
                  Text(
                    context.l10n.libraryTrackCount(songs.length),
                    style: AppTokens.meta(context),
                  ),
                  const SizedBox(height: AppTokens.s4),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      audioManager.replaceQueue(
                        songs,
                        playlistId: snapshot.source,
                        forceLinear: true,
                        clearCurrentSong: true,
                        origin: PlayOrigin.history,
                      );
                      appSnack(
                        context,
                        context.l10n.homePlayingCount(songs.length),
                        actionLabel: context.l10n.homeOpenPlayer,
                        onAction: PlayerPanel.open,
                      );
                    },
                    icon: const AppIcon(AppIcons.play),
                    label: Text(context.l10n.homePlayNow),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(double.infinity, 50),
                    ),
                  ),
                  const SizedBox(height: AppTokens.s2),
                  // Secondary action: a neutral tonal fill, not an outline.
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      audioManager.setPendingQueueReplacement(
                        songs,
                        playlistId: snapshot.source,
                      );
                      appSnack(
                        context,
                        context.l10n.homePlayAfterCount(songs.length),
                        actionLabel: context.l10n.actionCancel,
                        onAction: audioManager.cancelPendingQueueReplacement,
                      );
                    },
                    icon: const AppIcon(AppIcons.skipNext),
                    label: Text(context.l10n.homePlayAfterCurrent),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(double.infinity, 48),
                      backgroundColor: AppTokens.surface(2),
                      foregroundColor: AppTokens.fgPrimary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showMixOptions(
    BuildContext context,
    WidgetRef ref,
    String id,
    String currentTitle,
    String? description,
    List<Song> songs,
    bool isPinned,
  ) {
    showAppSheet(
      context,
      title: currentTitle,
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetAction(
            icon: AppIcons.playlistAdd,
            label: context.l10n.homeSaveToNewPlaylist,
            onTap: () async {
              Navigator.pop(sheetContext);
              final name = await showAppTextPrompt(
                context,
                title: context.l10n.playlistNameHint,
                initialValue: currentTitle,
              );
              if (name == null || !context.mounted) return;

              final notifier = ref.read(userDataProvider.notifier);
              await notifier.createPlaylist(name, songs.first.filename);
              if (songs.length > 1) {
                final newPlaylistId =
                    ref.read(userDataProvider).playlists.first.id;
                await notifier.bulkAddSongsToPlaylist(
                  newPlaylistId,
                  songs.skip(1).map((s) => s.filename).toList(),
                );
              }
              if (context.mounted) {
                appSnack(context, context.l10n.playlistCreated(name),
                    tone: AppTone.success);
              }
            },
          ),
          AppSheetAction(
            icon: isPinned ? AppIcons.pushPin : AppIcons.pushPin,
            label: isPinned
                ? context.l10n.homeUnpin
                : context.l10n.homePinRecommendation,
            onTap: () {
              Navigator.pop(sheetContext);
              ref.read(userDataProvider.notifier).pinRecommendation(
                    id,
                    !isPinned,
                    songs: !isPinned ? songs : null,
                    title: currentTitle,
                    description: description,
                  );
            },
          ),
          AppSheetAction(
            icon: AppIcons.edit,
            label: context.l10n.homeRenameRecommendation,
            onTap: () async {
              Navigator.pop(sheetContext);
              final newName = await showAppTextPrompt(
                context,
                title: context.l10n.homeRenameRecommendationTitle,
                initialValue: currentTitle,
              );
              if (newName == null) return;
              ref.read(userDataProvider.notifier).renameRecommendation(
                    id,
                    newName,
                    songs: songs,
                    description: description,
                  );
            },
          ),
          AppSheetAction(
            icon: AppIcons.delete,
            label: context.l10n.homeRemoveRecommendation,
            isDanger: true,
            onTap: () async {
              Navigator.pop(sheetContext);
              final confirmed = await showAppConfirm(
                context,
                title: context.l10n.homeRemoveRecommendationTitle,
                message:
                    context.l10n.homeRemoveRecommendationMessage(currentTitle),
                confirmLabel: context.l10n.queueActionRemove,
                isDanger: true,
              );
              if (confirmed == true) {
                ref.read(userDataProvider.notifier).removeRecommendation(id);
              }
            },
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider.select((s) => (
          showQuickPicks: s.showQuickPicks,
          showRecentQueues: s.showRecentQueues,
          showForYou: s.showForYou,
        )));
    final pullToRefreshEnabled =
        ref.watch(pullToRefreshEnabledProvider).value ?? false;
    final songsAsyncValue = ref.watch(songsProvider);
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final accent = AppTokens.accentOf(context, ref);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: songsAsyncValue.when(
        loading: () => const AppLoading(),
        error: (error, stack) => AppEmptyState(
          icon: AppIcons.error,
          title: context.l10n.homeErrorTitle,
          message: error.toString(),
          tone: AppTone.danger,
          actionLabel: context.l10n.homeTryAgain,
          actionIcon: AppIcons.refresh,
          onAction: () => ref.read(songsProvider.notifier).forceFullScan(),
        ),
        data: (songs) {
          final hasStreamedRows = ref.watch(
            userDataProvider.select((data) => data.remoteSongs.isNotEmpty),
          );
          // A streamed-only listener has playlists and no files: the library
          // grid is legitimately empty, but that is not a setup problem.
          if (songs.isEmpty && !hasStreamedRows) {
            return AppEmptyState(
              icon: AppIcons.musicOff,
              title: context.l10n.homeNoSongsTitle,
              message: context.l10n.homeNoSongsMessage,
              actionLabel: context.l10n.homeSelectFolder,
              actionIcon: AppIcons.folder,
              onAction: _selectMusicFolder,
            );
          }

          final sort = ref.watch(sortedSongsProvider(_homeSort)).value;
          final sortedSongs =
              identical(sort?.source, songs) ? sort!.sorted : songs;

          final topRecommendations = ref.watch(recommendationsProvider);
          final mixedPlaylists = ref.watch(mixedPlaylistsProvider);
          final queueHistory = ref.watch(queueHistoryProvider).value ?? [];
          final displayQueues = queueHistory.take(10).toList();
          final userPlaylists = ref
              .watch(userDataProvider.select((data) => data.playlists))
              .where((playlist) => !playlist.isRecommendation)
              .toList();
          final recent = ref.watch(recentAlbumsProvider);
          final wide = WideLayout.isWide(context);
          final shuffleButton = HeaderShuffleButton(
            tooltip: context.l10n.actionShuffleAll,
            color: accent,
            onShufflePressed: () => audioManager.shuffleAndPlay(songs),
            onShuffleAfterSong: () =>
                audioManager.shuffleAfterCurrentSong(songs),
            onShuffleAfterQueue: () =>
                audioManager.shuffleAfterCurrentQueue(songs),
          );
          final quickPickColumns = WideLayout.gridColumns(context, base: 2);

          Widget buildLibrary(ScrollPhysics physics) => NotificationListener(
                onNotification: handleScrollNotification,
                child: WideContentCenter(
                  child: CustomScrollView(
                    controller: widget.scrollController,
                    physics: physics,
                    slivers: [
                      // On a phone the dock carries search and the page opens
                      // straight on the covers.
                      if (!wide)
                        SliverPadding(
                          padding: EdgeInsets.only(
                            top: MediaQuery.paddingOf(context).top,
                          ),
                        )
                      else
                        AppSliverHeader(
                          title: 'wispie',
                          isScrolled: isScrolled,
                          actions: [
                            shuffleButton,
                            IconButton(
                              tooltip: context.l10n.actionSearch,
                              icon: const AppIcon(AppIcons.search),
                              onPressed: () =>
                                  context.pushApp(const SearchScreen()),
                            ),
                          ],
                        ),

                      if (recent.week.isNotEmpty)
                        _albumsSection(
                          label: context.l10n.homeThisWeek,
                          albums: recent.week,
                          shown: _weekAlbums,
                          audioManager: audioManager,
                          featured: true,
                        ),

                      // Quick Picks
                      if (settings.showQuickPicks &&
                          topRecommendations.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: AppSectionHeader(
                            large: true,
                            label: context.l10n.homeQuickPicks,
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(
                            AppTokens.gutter,
                            0,
                            AppTokens.gutter,
                            AppTokens.s2,
                          ),
                          sliver: SliverGrid(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: quickPickColumns,
                              mainAxisExtent: 60,
                              crossAxisSpacing: AppTokens.s2,
                              mainAxisSpacing: AppTokens.s2,
                            ),
                            delegate: SliverChildBuilderDelegate(
                              (context, index) => _buildQuickPickTile(
                                topRecommendations[index],
                                audioManager,
                                sortedSongs,
                              ),
                              childCount: topRecommendations.length.clamp(0, 6),
                            ),
                          ),
                        ),
                      ],

                      if (recent.earlier.isNotEmpty)
                        _albumsSection(
                          label: context.l10n.homeEarlier,
                          albums: recent.earlier,
                          shown: _earlierAlbums,
                          audioManager: audioManager,
                        ),

                      // Recent Queues
                      if (settings.showRecentQueues &&
                          displayQueues.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: AppSectionHeader(
                            large: true,
                            label: context.l10n.homeRecentQueues,
                            actionLabel: context.l10n.actionSeeAll,
                            onActionTap: () => PlayerPanel.open(
                              initialPane: PlayerPane.queue,
                              queueShowsHistory: true,
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: _computeMediaCarouselHeight(
                              context,
                              _queueCardSize,
                            ),
                            child: ListView.builder(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppTokens.gutter,
                              ),
                              itemCount: displayQueues.length,
                              itemBuilder: (context, index) => _buildQueueCard(
                                context,
                                ref,
                                displayQueues[index],
                                audioManager,
                              ),
                            ),
                          ),
                        ),
                      ],

                      // Your playlists, including the ones imported from
                      // YouTube, which live here rather than in the song grid.
                      if (userPlaylists.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: AppSectionHeader(
                            large: true,
                            label: context.l10n.homePlaylists,
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: _computeMediaCarouselHeight(
                              context,
                              _cardSize,
                            ),
                            child: ListView.builder(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppTokens.gutter,
                              ),
                              itemCount: userPlaylists.length,
                              itemBuilder: (context, index) =>
                                  _buildPlaylistCard(
                                context,
                                ref,
                                userPlaylists[index],
                              ),
                            ),
                          ),
                        ),
                      ],

                      // For You
                      if (settings.showForYou && mixedPlaylists.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: AppSectionHeader(
                            large: true,
                            label: context.l10n.homeForYou,
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: _computeMediaCarouselHeight(
                              context,
                              _cardSize,
                            ),
                            child: ListView.builder(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppTokens.gutter,
                              ),
                              itemCount: mixedPlaylists.length,
                              itemBuilder: (context, index) {
                                if (index < mixedPlaylists.length) {
                                  return _buildAutoPlaylistCard(
                                    mixedPlaylists[index],
                                    audioManager,
                                    ref,
                                  );
                                }
                                return const SizedBox.shrink();
                              },
                            ),
                          ),
                        ),
                      ],

                      // Library
                      if (sortedSongs.isNotEmpty)
                        SliverToBoxAdapter(
                          child: Row(
                            children: [
                              Expanded(
                                child: AppSectionHeader(
                                  large: true,
                                  label: context.l10n.libraryTitle,
                                  detail: context.l10n
                                      .libraryTrackCount(songs.length),
                                ),
                              ),
                              SortMenu(
                                sortOrder: _homeSort,
                                onSelected: (order) =>
                                    setState(() => _homeSort = order),
                              ),
                              if (!wide) shuffleButton,
                              const SizedBox(width: AppTokens.s2),
                            ],
                          ),
                        ),
                      SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final song = sortedSongs[index];
                          return SongListItem(
                            song: song,
                            heroTagPrefix: 'all_songs',
                            selectionScope: sortedSongs,
                            onTap: () => audioManager.playSong(
                              song,
                              contextQueue: sortedSongs,
                              playlistId: audioManager.currentPlaylistId,
                              origin: PlayOrigin.library,
                            ),
                          );
                        }, childCount: sortedSongs.length),
                      ),
                      const SliverPadding(
                        padding: EdgeInsets.only(
                            bottom: AppTokens.scrollBottomInset),
                      ),
                    ],
                  ),
                ),
              );

          if (!pullToRefreshEnabled) {
            return buildLibrary(const MotionScrollPhysics());
          }

          return AppPullToRefresh(
            onRefresh: () async {
              await Future.wait([
                ref.read(songsProvider.notifier).refresh(),
                ref.read(userDataProvider.notifier).refresh(force: true),
              ]);
            },
            builder: buildLibrary,
          );
        },
      ),
    );
  }
}

/// Resolves a saved queue's filenames back to songs, in queue order. Deleted
/// tracks drop out; the thumbnail uses the first remaining song's cover.
List<Song> _queueSnapshotSongs(
  Map<String, Song> byFilename,
  QueueSnapshot snapshot,
) {
  return [
    for (final filename in snapshot.songFilenames)
      if (byFilename[filename] case final song?) song,
  ];
}
