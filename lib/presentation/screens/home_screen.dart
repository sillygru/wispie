// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/l10n.dart';
import '../widgets/song_list_item.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../services/storage_service.dart';
import '../../models/song.dart';
import '../../providers/sorted_songs_provider.dart';
import '../widgets/sort_menu.dart';
import '../../models/home_section.dart';
import 'home_sections.dart';
import 'search_screen.dart';
import '../routes/app_page_route.dart';
import '../components/app_feedback.dart';
import '../components/app_pull_to_refresh.dart';
import '../components/app_screen_header.dart';
import '../components/scroll_chrome.dart';
import '../components/app_section_header.dart';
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
  /// Local to the home library list so the default is most played without
  /// changing the sort used by the Library tab.
  SongSortOrder _homeSort = SongSortOrder.playCount;

  /// Stays up while a new order is worked out, so the rows move only once.
  List<Song>? _lastSorted;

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

  /// The library is a list of its own at the end of the page.
  static Widget? _section(HomeSection section) => switch (section) {
        HomeSection.week => const HomeWeekSection(),
        HomeSection.earlier => const HomeEarlierSection(),
        HomeSection.playlists => const HomePlaylistsSection(),
        HomeSection.queues => const HomeQueuesSection(),
        HomeSection.quickPicks => const HomeQuickPicksSection(),
        HomeSection.favorites => const HomeFavoritesSection(),
        HomeSection.artists => const HomeArtistsSection(),
        HomeSection.library => null,
      };

  @override
  Widget build(BuildContext context) {
    final sections = ref.watch(settingsProvider.select((s) => s.homeSections));
    final bool showsLibrary = sections.contains(HomeSection.library);
    final pullToRefreshEnabled = ref.watch(pullToRefreshEnabledProvider);
    final songsAsyncValue = ref.watch(songsProvider);
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final accent = AppTokens.accentOf(context, ref);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: songsAsyncValue.when(
        skipLoadingOnReload: true,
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

          final sort = ref.watch(sortedSongsProvider(_homeSort));
          if (identical(sort.value?.source, songs)) {
            _lastSorted = sort.value!.sorted;
          } else if (sort.hasError) {
            _lastSorted = null;
          }
          final sortedSongs = _lastSorted ?? songs;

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

                      for (final section in sections)
                        if (_section(section) case final widget?)
                          SliverToBoxAdapter(child: widget),

                      // Library
                      if (showsLibrary && sortedSongs.isNotEmpty)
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
                        }, childCount: showsLibrary ? sortedSongs.length : 0),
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
