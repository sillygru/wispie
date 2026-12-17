import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../../models/song.dart';
import '../../providers/artist_album_art_provider.dart';
import '../../providers/providers.dart';
import '../../providers/selection_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/theme_provider.dart';
import '../../domain/services/cover_path.dart';
import '../../services/library_logic.dart';
import '../../services/online_metadata_service.dart';
import '../../services/youtube_service.dart';
import '../../services/passive_art_fetcher_service.dart';
import '../components/ambient_scaffold.dart';
import '../components/app_dialog.dart';
import '../components/app_feedback.dart';
import '../components/app_icon.dart';
import '../components/app_screen_header.dart';
import '../components/app_sheet.dart';
import '../routes/app_page_route.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import '../utils/youtube_error_message.dart';
import '../widgets/bulk_selection_bar.dart';
import '../widgets/duration_display.dart';
import '../widgets/collection_cover.dart';
import '../widgets/collection_accent.dart';
import '../widgets/song_list_item.dart';
import '../widgets/song_options_menu.dart';
import '../widgets/sort_menu.dart';
import '../components/transport_controls.dart';
import '../cover_gradient/gradient_detail_screen.dart';
import '../utils/wide_layout.dart';
import '../widgets/album_art_image.dart';
import '../widgets/album_card_selector.dart';
import 'select_songs_screen.dart';
import '../components/animated_removal.dart';
import '../../domain/models/play_source.dart';

class SongListScreen extends ConsumerStatefulWidget {
  final String title;
  final List<Song> songs;
  final String? playlistId;
  final bool isArtist;
  final bool isAlbum;
  final String? artistName;
  final String? albumName;

  const SongListScreen({
    super.key,
    required this.title,
    required this.songs,
    this.playlistId,
    this.isArtist = false,
    this.isAlbum = false,
    this.artistName,
    this.albumName,
  });

  @override
  ConsumerState<SongListScreen> createState() => _SongListScreenState();
}

class _SongListScreenState extends ConsumerState<SongListScreen> {
  // The header art path is checked once per path rather than on every build:
  // existsSync blocks the UI thread, and this screen rebuilds often.
  String? _artCheckedPath;
  bool _artExists = false;
  bool _artworkExists(String? path) {
    if (path == null) return false;
    if (path != _artCheckedPath) {
      _artCheckedPath = path;
      _artExists = File(path).existsSync();
    }
    return _artExists;
  }

  /// Where plays started here came from, for the taste model.
  PlayOrigin get _playOrigin => widget.playlistId != null
      ? PlayOrigin.playlist
      : widget.isAlbum
          ? PlayOrigin.album
          : widget.isArtist || _inferredLooksLikeArtist
              ? PlayOrigin.artist
              : PlayOrigin.folder;

  late bool _inferredLooksLikeArtist;
  final CollectionViewCache _view = CollectionViewCache();

  /// Selected album filter in the grouped artist view; null means "All songs".
  String? _selectedAlbum;

  /// Local sort for the grouped artist view. Null means the view default
  /// (most played). Kept off the global settings so opening an artist never
  /// re-sorts the rest of the library.
  SongSortOrder? _localSort;

  String get title => widget.title;
  List<Song> get songs => widget.songs;
  String? get playlistId => widget.playlistId;
  bool get isArtist => widget.isArtist;
  bool get isAlbum => widget.isAlbum;
  String? get artistName => widget.artistName;
  String? get albumName => widget.albumName;

  @override
  void initState() {
    super.initState();
    _refreshArtistHeuristic();
  }

  void _refreshArtistHeuristic() {
    _inferredLooksLikeArtist = !widget.isArtist &&
        LibraryLogic.looksLikeArtist(widget.songs, widget.title);
  }

  @override
  void didUpdateWidget(covariant SongListScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title ||
        oldWidget.isArtist != widget.isArtist ||
        !identical(oldWidget.songs, widget.songs)) {
      _refreshArtistHeuristic();
    }
    if (oldWidget.title != widget.title ||
        oldWidget.artistName != widget.artistName ||
        oldWidget.albumName != widget.albumName ||
        oldWidget.playlistId != widget.playlistId) {
      _selectedAlbum = null;
      _localSort = null;
    }
  }

  /// Wide-window pointer affordance: click cursor plus right-click menu.
  /// Same idiom as the library screen's desktop rows. Narrow windows get the
  /// row untouched — long-press and the overflow button already cover touch.
  Widget _desktopRow(
    BuildContext context,
    WidgetRef ref, {
    required Song song,
    required Widget child,
  }) {
    if (!WideLayout.isWide(context)) return child;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTap: () => showSongOptionsMenu(
          context,
          ref,
          song.filename,
          song.title,
          song: song,
          playlistId: playlistId,
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Full-bleed variant: single flag check for artist/album/playlist only.
    // Favorites, folders and other lists keep the legacy layout.
    final bool useFullBleed = ref.watch(
      settingsProvider.select((s) => s.fullBleedDesignEnabled),
    );
    // A streamed collection has no legacy layout that renders its art.
    final bool streamed = songs.isNotEmpty && songs.every((s) => s.isRemote);
    final bool inferredLooksLikeArtist = _inferredLooksLikeArtist;
    final bool looksLikeArtist = isArtist || inferredLooksLikeArtist;
    if (useFullBleed || streamed) {
      final bool looksArtist = looksLikeArtist;
      final String lowerTitle = title.toLowerCase();
      final bool looksAlbum = isAlbum ||
          (!looksArtist &&
              songs.isNotEmpty &&
              songs.any(
                (s) =>
                    s.album.toLowerCase().contains(lowerTitle) ||
                    lowerTitle.contains(s.album.toLowerCase()),
              ));
      if (playlistId != null || looksArtist || looksAlbum || streamed) {
        return GradientDetailScreen(
          title: title,
          songs: songs,
          playlistId: playlistId,
          isArtist: isArtist,
          isAlbum: isAlbum,
          artistName: artistName,
          albumName: albumName,
        );
      }
    }
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final isSelectionMode =
        ref.watch(selectionProvider.select((s) => s.isSelectionMode));
    final sortOrder = ref.watch(settingsProvider.select((s) => s.sortOrder));
    final userData = ref.watch(userDataProvider);
    final shuffleConfig = audioManager.shuffleStateNotifier.value.config;
    final playCounts = ref.watch(playCountsProvider);
    final lastPlayedAsync = ref.watch(lastPlayedTimestampsProvider);
    final lastPlayedTimestamps = lastPlayedAsync.asData?.value ?? const {};

    // Multi-album artists get the grouped layout (All songs + album chips).
    // The check runs on the raw set — order-independent — so it agrees with
    // the post-sort gate below.
    final bool multiAlbumArtist = playlistId == null &&
        looksLikeArtist &&
        !isAlbum &&
        _view.hasMultipleAlbums(songs, playCounts: playCounts);

    // Grouped artist lists default to most-played; the SortMenu on this
    // screen then refines that local default instead of the global setting.
    // Album views and the grouped artist view keep their own sort so changing
    // it never re-sorts the rest of the library. Selecting an album inside an
    // artist switches the default to song date.
    final bool usesLocalSort = multiAlbumArtist || widget.isAlbum;
    final bool albumContext =
        widget.isAlbum || (multiAlbumArtist && _selectedAlbum != null);
    final SongSortOrder effectiveSortOrder = usesLocalSort
        ? (_localSort ??
            (albumContext
                ? SongSortOrder.songDateOldNew
                : SongSortOrder.playCount))
        : sortOrder;

    final sortedSongs = _view.sortSongs(
      songs,
      effectiveSortOrder,
      userData: userData,
      shuffleConfig: shuffleConfig,
      playCounts: playCounts,
      lastPlayedTimestamps: lastPlayedTimestamps,
    );

    final bool canFetchCover = playlistId == null;

    final bool effectiveIsArtist = isArtist ||
        (playlistId == null &&
            !isAlbum &&
            sortedSongs.isNotEmpty &&
            inferredLooksLikeArtist);

    final bool effectiveIsAlbum = isAlbum ||
        (playlistId == null &&
            !effectiveIsArtist &&
            sortedSongs.isNotEmpty &&
            sortedSongs.any(
              (s) =>
                  s.album.toLowerCase().contains(title.toLowerCase()) ||
                  title.toLowerCase().contains(s.album.toLowerCase()),
            ));

    final String effectiveArtistName = (artistName ??
            (effectiveIsArtist
                ? title
                : (sortedSongs.isNotEmpty ? sortedSongs.first.artist : '')))
        .trim();

    final String effectiveAlbumName = (albumName ??
            (effectiveIsAlbum
                ? title
                : (sortedSongs.isNotEmpty ? sortedSongs.first.album : title)))
        .trim();

    final String? artworkPath = effectiveIsArtist
        ? ref.watch(artistAlbumArtProvider).getArtistArt(effectiveArtistName)
        : (effectiveIsAlbum
            ? ref.watch(artistAlbumArtProvider).getAlbumArt(
                  effectiveAlbumName,
                  artistName: effectiveArtistName,
                )
            : null);

    final bool hasCustomArtwork =
        artworkPath != null && _artworkExists(artworkPath);

    // Streamed collections already carry their catalogue art.
    if (!streamed) {
      if (effectiveIsArtist && !hasCustomArtwork) {
        PassiveArtFetcherService.instance.fetchArtistArtIfNeeded(
          effectiveArtistName,
        );
      } else if (effectiveIsAlbum && !hasCustomArtwork) {
        PassiveArtFetcherService.instance.fetchAlbumArtIfNeeded(
          effectiveAlbumName,
          effectiveArtistName,
        );
      }
    }

    void handleFetchCover() {
      if (effectiveIsArtist) {
        _showChangeArtistArtworkDialog(
          context,
          ref,
          effectiveArtistName,
          sortedSongs,
        );
      } else if (effectiveIsAlbum) {
        _showChangeAlbumArtworkDialog(
          context,
          ref,
          effectiveAlbumName,
          effectiveArtistName,
          sortedSongs,
        );
      } else {
        _showChangeArtistArtworkDialog(context, ref, title, sortedSongs);
      }
    }

    // Grouped artist layout: albums ordered by total plays, songs filtered
    // to the selected chip. The selection clamps back to All songs if the
    // album disappears (e.g. metadata edit) instead of showing an empty list.
    final bool showAlbumGroups = effectiveIsArtist &&
        playlistId == null &&
        _view.hasMultipleAlbums(songs, playCounts: playCounts);
    final Map<String, List<Song>> albumGroups = showAlbumGroups
        ? _view.albumGroups(songs, playCounts: playCounts)
        : const {};
    final List<String> orderedAlbums = showAlbumGroups
        ? _view.orderedAlbums(songs, playCounts: playCounts)
        : const [];
    final String? selectedAlbum = showAlbumGroups &&
            _selectedAlbum != null &&
            albumGroups.containsKey(_selectedAlbum)
        ? _selectedAlbum
        : null;
    List<Song> visibleSongs = sortedSongs;
    if (showAlbumGroups && selectedAlbum != null) {
      final allowed =
          albumGroups[selectedAlbum]!.map((s) => s.filename).toSet();
      visibleSongs =
          sortedSongs.where((s) => allowed.contains(s.filename)).toList();
    }

    final isWide = WideLayout.isWide(context);
    // Scales down on narrow windows so the header artwork stops eating the
    // list's vertical room in a short portrait window.
    final artSide = math.min(
      220.0,
      MediaQuery.sizeOf(context).width * 0.55,
    );

    Widget buildArtwork() {
      return GestureDetector(
        onTap: canFetchCover ? handleFetchCover : null,
        onLongPress: canFetchCover ? handleFetchCover : null,
        child: SizedBox(
          width: artSide,
          height: artSide,
          child: ClipRRect(
            borderRadius: AppTokens.brMd,
            child: hasCustomArtwork
                ? Image.file(
                    File(artworkPath),
                    width: artSide,
                    height: artSide,
                    cacheWidth: 550,
                    cacheHeight: 550,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        CollectionCover(songs: sortedSongs, size: artSide),
                  )
                : CollectionCover(songs: sortedSongs, size: artSide),
          ),
        ),
      );
    }

    Widget buildTitleBlock() {
      return Column(
        crossAxisAlignment:
            isWide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onLongPress: playlistId != null
                ? () => _showRenameDialog(context, ref)
                : null,
            child: Text(
              title,
              style: AppTokens.screenTitle(context),
              textAlign: isWide ? TextAlign.start : TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: AppTokens.s2),
          if (visibleSongs.isNotEmpty)
            CollectionDurationDisplay(
              songs: visibleSongs,
              showSongCount: true,
              compact: true,
              style: AppTokens.meta(context),
            ),
        ],
      );
    }

    Widget buildActions() {
      return Wrap(
        alignment: isWide ? WrapAlignment.start : WrapAlignment.center,
        spacing: 16,
        runSpacing: 12,
        children: [
          FilledButton.tonalIcon(
            onPressed: visibleSongs.isNotEmpty
                ? () {
                    audioManager.shuffleAndPlay(visibleSongs,
                        saveSnapshot: false, origin: _playOrigin);
                  }
                : null,
            icon: const AppIcon(AppIcons.shuffle),
            label: Text(l10n.songListShuffle),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 14,
              ),
            ),
          ),
          CollectionPlaybackBuilder(
            audioManager: audioManager,
            songs: visibleSongs,
            builder: (context, isCurrent, playing) {
              final bool showPause = isCurrent && playing;
              return FilledButton.icon(
                onPressed: visibleSongs.isNotEmpty
                    ? () {
                        if (isCurrent) {
                          audioManager.togglePlayPause();
                          return;
                        }
                        audioManager.replaceQueue(
                          visibleSongs,
                          playlistId: playlistId,
                          forceLinear: true,
                          clearCurrentSong: true,
                          origin: _playOrigin,
                        );
                      }
                    : null,
                icon: PlayPauseMorphIcon(
                  playing: showPause,
                  size: AppTokens.iconMd,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
                label: AnimatedSwitcher(
                  duration: AppTokens.dFast,
                  child: Text(
                    showPause
                        ? l10n.songListPause
                        : (isCurrent ? l10n.songListResume : l10n.songListPlay),
                    key: ValueKey<String>(
                        showPause ? 'p' : (isCurrent ? 'r' : 'pl')),
                  ),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 14,
                  ),
                ),
              );
            },
          ),
        ],
      );
    }

    return PopScope(
      canPop: !isSelectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (isSelectionMode) {
          ref.read(selectionProvider.notifier).exitSelectionMode();
        }
      },
      // Everything below is tinted from this collection's own cover, not from
      // whatever is playing. Artists and albums are browsed, not listened to,
      // so borrowing the current track's hue made the page change colour as
      // the queue moved on.
      child: CollectionAccent(
        artworkPath: hasCustomArtwork ? artworkPath : null,
        songs: sortedSongs,
        fallback: ref.watch(themeProvider).extractedColor ??
            Theme.of(context).colorScheme.primary,
        child: AmbientScaffold(
          body: Stack(
            children: [
              WideContentCenter(
                child: CustomScrollView(
                  slivers: [
                    AppSliverHeader(
                      title: title,
                      large: false,
                      floating: true,
                      snap: true,
                      actions: [
                        if (usesLocalSort)
                          SortMenu(
                            sortOrder: effectiveSortOrder,
                            onSelected: (order) =>
                                setState(() => _localSort = order),
                          )
                        else
                          const SortMenu(),
                        if (canFetchCover)
                          IconButton(
                            icon: const AppIcon(AppIcons.imageSearch),
                            onPressed: handleFetchCover,
                            tooltip: effectiveIsArtist
                                ? l10n.songListFetchArtistCover
                                : (effectiveIsAlbum
                                    ? l10n.songListFetchAlbumCover
                                    : l10n.songListFetchCover),
                          ),
                        if (playlistId != null)
                          IconButton(
                            icon: const AppIcon(AppIcons.moreVert),
                            onPressed: () => _showPlaylistOptions(context, ref),
                            tooltip: l10n.songListPlaylistOptions,
                          ),
                        if (playlistId == null &&
                            !effectiveIsArtist &&
                            !effectiveIsAlbum &&
                            sortedSongs.length >= 2)
                          IconButton(
                            icon: const AppIcon(AppIcons.merge),
                            onPressed: () async {
                              final result =
                                  await context.pushApp<Map<String, dynamic>>(
                                SelectSongsScreen(
                                  songs: sortedSongs,
                                  title: l10n.songListSelectSongsToMerge,
                                ),
                              );
                              if (result != null && context.mounted) {
                                final selected =
                                    result['filenames'] as List<String>;
                                final priority = result['priority'] as String?;
                                if (selected.length >= 2) {
                                  try {
                                    await ref
                                        .read(userDataProvider.notifier)
                                        .createMergedGroup(
                                          selected,
                                          priorityFilename: priority,
                                        );
                                    if (context.mounted) {
                                      appSnack(
                                        context,
                                        l10n.songListMergedSongs(
                                            selected.length),
                                      );
                                    }
                                  } catch (e) {
                                    if (context.mounted) {
                                      appSnack(context,
                                          l10n.songListMergeError('$e'));
                                    }
                                  }
                                }
                              }
                            },
                            tooltip: l10n.songListMergeSongs,
                          ),
                      ],
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: isWide
                            ? Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 24),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    buildArtwork(),
                                    const SizedBox(width: 32),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          buildTitleBlock(),
                                          const SizedBox(height: 20),
                                          buildActions(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Column(
                                children: [
                                  const SizedBox(height: 16),
                                  Center(child: buildArtwork()),
                                  const SizedBox(height: 16),
                                  buildTitleBlock(),
                                  const SizedBox(height: 24),
                                  buildActions(),
                                  const SizedBox(height: 24),
                                ],
                              ),
                      ),
                    ),
                    if (showAlbumGroups)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: AppTokens.s3),
                          child: AlbumCardSelector(
                            allSongs: songs,
                            albums: orderedAlbums,
                            albumGroups: albumGroups,
                            selected: selectedAlbum,
                            artistName: effectiveArtistName,
                            onSelected: (album) => setState(() {
                              _selectedAlbum = album;
                              _localSort = null;
                            }),
                          ),
                        ),
                      ),
                    if (visibleSongs.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: AppEmptyState(
                          icon: AppIcons.musicNote,
                          title: l10n.songListEmpty,
                        ),
                      )
                    else
                      SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final song = visibleSongs[index];

                          return _desktopRow(
                            context,
                            ref,
                            song: song,
                            child: SongListItem(
                              song: song,
                              heroTagPrefix: 'song_list_$title',
                              selectionScope: visibleSongs,
                              playlistId: playlistId,
                              onTap: () async {
                                final songByFilename =
                                    ref.read(songsByFilenameProvider);
                                final selectedSong =
                                    songByFilename[song.filename] ?? song;
                                // Availability is resolved when the stream is
                                // fetched, so a remote row is always worth the
                                // attempt: refusing here made a saved track look
                                // like a dead button.
                                final contextSongs = visibleSongs
                                    .map((item) =>
                                        songByFilename[item.filename] ?? item)
                                    .toList();
                                try {
                                  await audioManager.playSong(
                                    selectedSong,
                                    contextQueue: contextSongs,
                                    playlistId: playlistId,
                                    origin: _playOrigin,
                                  );
                                } on YouTubeApiException catch (error) {
                                  if (!context.mounted) return;
                                  appSnack(
                                    context,
                                    YouTubeErrorMessage.forError(
                                      error,
                                      AppLocalizations.of(context),
                                    ),
                                    tone: AppTone.danger,
                                  );
                                }
                              },
                            ),
                          );
                        }, childCount: visibleSongs.length),
                      ),
                    // Room for the selection bar, which floats over the list.
                    const SliverPadding(
                      padding:
                          EdgeInsets.only(bottom: AppTokens.scrollBottomInset),
                    ),
                  ],
                ),
              ),
              // Inside the library tab the shell's own bar serves this page.
              if (!LibraryTabScope.isEmbedded(context))
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SelectionBarSlot(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showPlaylistOptions(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    if (playlistId == null) return;

    showAppSheet(
      context,
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetAction(
            icon: AppIcons.edit,
            label: l10n.actionRename,
            onTap: () {
              Navigator.pop(sheetContext);
              _showRenameDialog(context, ref);
            },
          ),
          AppSheetAction(
            icon: AppIcons.delete,
            label: l10n.actionDelete,
            isDanger: true,
            onTap: () {
              Navigator.pop(sheetContext);
              _showDeleteConfirmation(context, ref);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showRenameDialog(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    if (playlistId == null) return;

    final newName = await showAppTextPrompt(
      context,
      title: l10n.songListRenamePlaylist,
      initialValue: title,
      confirmLabel: l10n.actionRename,
    );
    if (newName != null && newName != title) {
      ref
          .read(userDataProvider.notifier)
          .updatePlaylistName(playlistId!, newName);
    }
  }

  Future<void> _showDeleteConfirmation(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l10n = AppLocalizations.of(context);
    if (playlistId == null) return;

    final confirmed = await showAppConfirm(
      context,
      title: l10n.songListDeletePlaylist,
      message: l10n.songListDeletePlaylistConfirm(title),
      confirmLabel: l10n.actionDelete,
      isDanger: true,
    );
    if (confirmed == true && context.mounted) {
      final notifier = ref.read(userDataProvider.notifier);
      final String id = playlistId!;
      Navigator.pop(context);
      AnimatedRemoval.run(id, () => notifier.deletePlaylist(id));
    }
  }

  Future<void> _showChangeArtistArtworkDialog(
    BuildContext context,
    WidgetRef ref,
    String artist,
    List<Song> songs,
  ) async {
    final l10n = AppLocalizations.of(context);
    final onlineService = OnlineMetadataService.instance;
    // Streamed tracks already carry catalogue art; a name search finds nothing
    // and only delays the picker.
    final streamed = songs.isNotEmpty && songs.every((song) => song.isRemote);
    final results = <Map<String, String>>[
      ...OnlineMetadataService.songCoverCandidates(songs),
    ];

    if (!streamed) {
      appSnack(context, l10n.songListSearchingArtwork(artist));
      try {
        results.addAll(await onlineService.searchArtistImageCandidates(artist));
      } catch (_) {}
    }

    if (!context.mounted) return;

    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.songListSelectArtwork(artist)),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const AppIcon(AppIcons.musicNote),
                title: Text(l10n.songListUseDefaultArtwork),
                subtitle: Text(l10n.songListRemoveCustomArtwork),
                onTap: () => Navigator.pop(dialogContext, 'reset'),
              ),
              ListTile(
                leading: const AppIcon(AppIcons.image),
                title: Text(l10n.songListChooseCustomImage),
                subtitle: Text(l10n.songListSelectFromDevice),
                onTap: () => Navigator.pop(dialogContext, 'custom'),
              ),
              if (results.isNotEmpty) const Divider(),
              ...results.map(
                (res) => ListTile(
                  leading: AlbumArtImage(
                    url: res['url']!,
                    width: 48,
                    height: 48,
                    errorWidget: const AppIcon(AppIcons.image),
                  ),
                  title: Text(l10n.songListArtworkFrom('${res['source']}')),
                  subtitle: res['url']!.startsWith('http')
                      ? Text(
                          res['url']!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      : null,
                  onTap: () => Navigator.pop(dialogContext, res['url']),
                ),
              ),
              if (results.isEmpty)
                Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Text(l10n.songListNoOnlineArtwork),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, null),
            child: Text(l10n.actionCancel),
          ),
        ],
      ),
    );

    if (selected == null) return;

    if (selected == 'reset') {
      await ref.read(artistAlbumArtProvider.notifier).removeArtistArt(artist);
      if (context.mounted) {
        appSnack(context, l10n.songListDefaultArtworkRestored);
      }
      return;
    }

    if (selected == 'custom') {
      final picked = await FilePicker.pickFile(
        type: FileType.image,
      );
      final localPath = picked?.path;
      if (localPath != null) {
        await ref.read(artistAlbumArtProvider.notifier).setArtistArt(
              artistName: artist,
              localPath: localPath,
              source: 'custom',
            );
        if (context.mounted) {
          appSnack(context, l10n.songListArtworkUpdated(artist));
        }
      }
      return;
    }

    // A cover taken from one of the songs is already a file.
    final String? songCover = CoverPath.toLocalPath(selected);
    if (songCover != null) {
      await ref.read(artistAlbumArtProvider.notifier).setArtistArt(
            artistName: artist,
            localPath: songCover,
            source: 'song',
          );
      if (context.mounted) {
        appSnack(context, l10n.songListArtworkUpdated(artist));
      }
      return;
    }

    if (context.mounted) appSnack(context, l10n.songListDownloadingArtwork);
    final localPath = await onlineService.downloadAndCacheCover(
      selected,
      'artist_$artist',
    );

    if (localPath != null && context.mounted) {
      await ref.read(artistAlbumArtProvider.notifier).setArtistArt(
            artistName: artist,
            localPath: localPath,
            imageUrl: selected,
            source: 'online',
          );
      if (context.mounted) {
        appSnack(context, l10n.songListArtworkUpdated(artist));
      }
    } else if (context.mounted) {
      appSnack(context, l10n.songListArtworkDownloadFailed);
    }
  }

  Future<void> _showChangeAlbumArtworkDialog(
    BuildContext context,
    WidgetRef ref,
    String album,
    String artist,
    List<Song> songs,
  ) async {
    final l10n = AppLocalizations.of(context);
    final onlineService = OnlineMetadataService.instance;
    final compositeKey = artist.isNotEmpty ? '$artist|$album' : album;
    final streamed = songs.isNotEmpty && songs.every((song) => song.isRemote);
    final results = <Map<String, String>>[
      ...OnlineMetadataService.songCoverCandidates(songs),
    ];

    if (!streamed) {
      appSnack(context, l10n.songListSearchingArtwork(album));
      try {
        results.addAll(
          await onlineService.searchAlbumImageCandidates(
            album,
            artistName: artist,
          ),
        );
      } catch (_) {}
    }

    if (!context.mounted) return;

    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.songListSelectArtwork(album)),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const AppIcon(AppIcons.musicNote),
                title: Text(l10n.songListUseDefaultArtwork),
                subtitle: Text(l10n.songListRemoveCustomArtwork),
                onTap: () => Navigator.pop(dialogContext, 'reset'),
              ),
              ListTile(
                leading: const AppIcon(AppIcons.image),
                title: Text(l10n.songListChooseCustomImage),
                subtitle: Text(l10n.songListSelectFromDevice),
                onTap: () => Navigator.pop(dialogContext, 'custom'),
              ),
              if (results.isNotEmpty) const Divider(),
              ...results.map(
                (res) => ListTile(
                  leading: AlbumArtImage(
                    url: res['url']!,
                    width: 48,
                    height: 48,
                    errorWidget: const AppIcon(AppIcons.image),
                  ),
                  title: Text(l10n.songListArtworkFrom('${res['source']}')),
                  subtitle: res['url']!.startsWith('http')
                      ? Text(
                          res['url']!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      : null,
                  onTap: () => Navigator.pop(dialogContext, res['url']),
                ),
              ),
              if (results.isEmpty)
                Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Text(l10n.songListNoOnlineArtwork),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, null),
            child: Text(l10n.actionCancel),
          ),
        ],
      ),
    );

    if (selected == null) return;

    if (selected == 'reset') {
      await ref
          .read(artistAlbumArtProvider.notifier)
          .removeAlbumArt(compositeKey);
      if (context.mounted) {
        appSnack(context, l10n.songListDefaultArtworkRestored);
      }
      return;
    }

    if (selected == 'custom') {
      final picked = await FilePicker.pickFile(
        type: FileType.image,
      );
      final localPath = picked?.path;
      if (localPath != null) {
        await ref.read(artistAlbumArtProvider.notifier).setAlbumArt(
              albumKey: compositeKey,
              albumName: album,
              artistName: artist.isNotEmpty ? artist : null,
              localPath: localPath,
              source: 'custom',
            );
        if (context.mounted) {
          appSnack(context, l10n.songListArtworkUpdated(album));
        }
      }
      return;
    }

    // A cover taken from one of the songs is already a file.
    final String? songCover = CoverPath.toLocalPath(selected);
    if (songCover != null) {
      await ref.read(artistAlbumArtProvider.notifier).setAlbumArt(
            albumKey: compositeKey,
            albumName: album,
            artistName: artist.isNotEmpty ? artist : null,
            localPath: songCover,
            source: 'song',
          );
      if (context.mounted) {
        appSnack(context, l10n.songListArtworkUpdated(album));
      }
      return;
    }

    if (context.mounted) appSnack(context, l10n.songListDownloadingArtwork);
    final localPath = await onlineService.downloadAndCacheCover(
      selected,
      'album_$compositeKey',
    );

    if (localPath != null && context.mounted) {
      await ref.read(artistAlbumArtProvider.notifier).setAlbumArt(
            albumKey: compositeKey,
            albumName: album,
            artistName: artist.isNotEmpty ? artist : null,
            localPath: localPath,
            imageUrl: selected,
            source: 'online',
          );
      if (context.mounted) {
        appSnack(context, l10n.songListArtworkUpdated(album));
      }
    } else if (context.mounted) {
      appSnack(context, l10n.songListArtworkDownloadFailed);
    }
  }
}
