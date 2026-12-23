import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/artist_album_art_provider.dart';
import '../../providers/providers.dart';
import '../../providers/selection_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/color_extraction_service.dart';
import '../../services/library_logic.dart';
import '../../services/passive_art_fetcher_service.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../components/app_dialog.dart';
import '../components/app_feedback.dart';
import '../components/app_icon.dart';
import '../components/app_round_button.dart';
import '../components/app_section_header.dart';
import '../components/app_sheet.dart';
import '../components/progressive_edge_fade.dart';
import '../components/song_actions.dart';
import '../routes/app_page_route.dart';
import '../screens/select_songs_screen.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import '../tokens/player_tokens.dart';
import '../widgets/ambient_background.dart';
import '../widgets/song_list_item.dart';
import '../utils/wide_layout.dart';
import '../widgets/album_art_image.dart';
import '../widgets/album_card_selector.dart';
import '../widgets/bulk_selection_bar.dart';
import '../widgets/clickable_artist_text.dart';
import '../widgets/duration_display.dart';
import '../widgets/sort_menu.dart';
import '../components/transport_controls.dart';
import 'collection_artwork_picker.dart';
import '../../providers/browse_palette_provider.dart';
import 'floating_mini_player.dart';
import 'glass_chrome.dart';
import '../components/animated_removal.dart';
import '../../domain/models/play_source.dart';

/// Shared artist/album/playlist layout over a continuous cover gradient.
///
/// Same data and actions as [SongListScreen], restructured over one continuous
/// clamped gradient with a floating glass top bar and floating mini player.
class GradientDetailScreen extends ConsumerStatefulWidget {
  final String title;
  final List<Song> songs;
  final String? playlistId;
  final bool isArtist;
  final bool isAlbum;
  final String? artistName;
  final String? albumName;

  /// A catalogue page: its art comes with it, and it owns no local files.
  final bool fromCatalogue;

  /// Albums the catalogue named for this artist, leading the album carousel.
  final List<OnlineAlbumCard> onlineAlbums;

  /// Opens one of [onlineAlbums]; the caller owns that navigation.
  final ValueChanged<OnlineAlbumCard>? onOpenOnlineAlbum;

  const GradientDetailScreen({
    super.key,
    required this.title,
    required this.songs,
    this.playlistId,
    this.isArtist = false,
    this.isAlbum = false,
    this.artistName,
    this.albumName,
    this.fromCatalogue = false,
    this.onlineAlbums = const [],
    this.onOpenOnlineAlbum,
  });

  @override
  ConsumerState<GradientDetailScreen> createState() =>
      _GradientDetailScreenState();
}

class _GradientDetailScreenState extends ConsumerState<GradientDetailScreen> {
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
  String? _selectedAlbum;
  SongSortOrder? _localSort;
  final ScrollController _scroll = ScrollController();
  // Scroll position drives the hero parallax and the top bar through this
  // notifier only. Nothing may call setState from the scroll listener:
  // that rebuilt the screen (and re-sorted the song list) on every tick.
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0);
  Color? _detailAccent;
  bool _detailNeutral = false;
  String _paletteKey = '';
  final CollectionViewCache _view = CollectionViewCache();
  late final BrowsePaletteNotifier _browsePalette;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _browsePalette = ref.read(browsePaletteProvider.notifier);
    _refreshArtistHeuristic();
  }

  void _refreshArtistHeuristic() {
    _inferredLooksLikeArtist = !widget.isArtist &&
        LibraryLogic.looksLikeArtist(widget.songs, widget.title);
  }

  @override
  void dispose() {
    // Deferred: providers can't be modified while the tree is finalizing.
    Future.microtask(() => _browsePalette.release(this));
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _scrollOffset.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!mounted || !_scroll.hasClients) return;
    _scrollOffset.value = _scroll.offset;
  }

  @override
  void didUpdateWidget(covariant GradientDetailScreen oldWidget) {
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

  Future<void> _ensurePalette(String? artworkPath, List<Song> songs) async {
    final coverSong = LibraryLogic.pickCoverSong(songs);
    final String key = artworkPath ?? coverSong?.filename ?? '';
    if (key.isEmpty || key == _paletteKey) return;
    _paletteKey = key;
    // Prefer the header artwork; fall back to the collection's most-listened
    // cover.
    final String? path = (artworkPath == null || artworkPath.isEmpty)
        ? coverSong?.coverUrl
        : artworkPath;
    if (path == null || path.isEmpty) return;
    try {
      // Handles a local file and a streamed track's http cover alike.
      final palette = await ColorExtractionService.extractPaletteForCover(path);
      if (!mounted) return;
      if (palette == null) return;
      _browsePalette.claim(this, palette);
      setState(() {
        _detailAccent = palette.color;
        _detailNeutral = palette.isNeutral;
      });
    } catch (_) {
      // Keep the theme accent fallback; background stays dark regardless.
    }
  }

  @override
  Widget build(BuildContext context) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final isSelectionMode =
        ref.watch(selectionProvider.select((s) => s.isSelectionMode));
    final sortOrder = ref.watch(settingsProvider.select((s) => s.sortOrder));
    final userData = ref.watch(userDataProvider);
    final shuffleConfig = audioManager.shuffleStateNotifier.value.config;
    final playCounts = ref.watch(playCountsProvider);
    final lastPlayedAsync = ref.watch(lastPlayedTimestampsProvider);
    final lastPlayedTimestamps = lastPlayedAsync.asData?.value ?? const {};
    final bool inferredLooksLikeArtist = _inferredLooksLikeArtist;
    final bool looksLikeArtist = widget.isArtist || inferredLooksLikeArtist;

    final bool multiAlbumArtist = widget.playlistId == null &&
        (widget.isArtist || looksLikeArtist) &&
        !widget.isAlbum &&
        _view.hasMultipleAlbums(widget.songs, playCounts: playCounts);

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

    final List<Song> sortedSongs = _view.sortSongs(
      widget.songs,
      effectiveSortOrder,
      userData: userData,
      shuffleConfig: shuffleConfig,
      playCounts: playCounts,
      lastPlayedTimestamps: lastPlayedTimestamps,
    );

    final bool effectiveIsArtist = widget.isArtist ||
        (widget.playlistId == null &&
            !widget.isAlbum &&
            sortedSongs.isNotEmpty &&
            inferredLooksLikeArtist);

    final bool effectiveIsAlbum = widget.isAlbum ||
        (widget.playlistId == null &&
            !effectiveIsArtist &&
            sortedSongs.isNotEmpty &&
            sortedSongs.any(
              (s) =>
                  s.album.toLowerCase().contains(widget.title.toLowerCase()) ||
                  widget.title.toLowerCase().contains(s.album.toLowerCase()),
            ));

    final String effectiveArtistName = (widget.artistName ??
            (effectiveIsArtist
                ? widget.title
                : (sortedSongs.isNotEmpty ? sortedSongs.first.artist : '')))
        .trim();

    final String effectiveAlbumName = (widget.albumName ??
            (effectiveIsAlbum
                ? widget.title
                : (sortedSongs.isNotEmpty
                    ? sortedSongs.first.album
                    : widget.title)))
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

    final bool streamed =
        sortedSongs.isNotEmpty && sortedSongs.every((song) => song.isRemote);
    if (!widget.fromCatalogue && !streamed) {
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

    final bool showAlbumGroups = effectiveIsArtist &&
        widget.playlistId == null &&
        _view.hasMultipleAlbums(widget.songs, playCounts: playCounts);
    final Map<String, List<Song>> albumGroups = showAlbumGroups
        ? _view.albumGroups(widget.songs, playCounts: playCounts)
        : const {};
    final List<String> orderedAlbums = showAlbumGroups
        ? _view.orderedAlbums(widget.songs, playCounts: playCounts)
        : const [];
    final String? selectedAlbum = showAlbumGroups &&
            _selectedAlbum != null &&
            albumGroups.containsKey(_selectedAlbum)
        ? _selectedAlbum
        : null;
    List<Song> visibleSongs = sortedSongs;
    if (showAlbumGroups && selectedAlbum != null) {
      final Set<String> allowed =
          albumGroups[selectedAlbum]!.map((s) => s.filename).toSet();
      visibleSongs =
          sortedSongs.where((s) => allowed.contains(s.filename)).toList();
    }

    final themeAccent = ref.watch(themeProvider).extractedColor ??
        Theme.of(context).colorScheme.primary;
    final bool themeNeutral =
        ref.watch(themeProvider.select((t) => t.isNeutralCover));
    final Color baseAccent = _detailAccent ?? themeAccent;
    final bool baseNeutral =
        _detailAccent != null ? _detailNeutral : themeNeutral;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _ensurePalette(hasCustomArtwork ? artworkPath : null, sortedSongs);
      }
    });

    final ThemeData appTheme = Theme.of(context);
    final ThemeData pageTheme =
        AppTheme.forAccent(baseAccent, isNeutral: baseNeutral);

    final bool canFetchCover =
        widget.playlistId == null && !widget.fromCatalogue;
    void handleFetchCover() {
      changeCollectionArtwork(
        context,
        ref,
        artist: effectiveIsArtist || effectiveIsAlbum
            ? effectiveArtistName
            : widget.title,
        album:
            effectiveIsAlbum && !effectiveIsArtist ? effectiveAlbumName : null,
        songs: sortedSongs,
      );
    }

    final Song? firstSong = LibraryLogic.pickCoverSong(sortedSongs);
    final String? customArt = artworkPath;
    final MediaQueryData mq = MediaQuery.of(context);
    final double dpr = mq.devicePixelRatio;
    final double topPad = mq.padding.top;

    // Layout: anything with a cover, playlists included, gets the full-bleed
    // hero. Only coverless entries fall back to the cover card.
    final bool hasAnyCover =
        hasCustomArtwork || (firstSong?.coverUrl ?? '').isNotEmpty;
    final bool photoHero = hasAnyCover;
    final double photoH = (mq.size.height * 0.5).clamp(320.0, 520.0);
    final double cardSide = (mq.size.width * 0.62).clamp(180.0, 300.0);
    final double cardTop = topPad + 68;
    // One art widget serves both heroes, so it decodes at the width it will
    // actually paint at.
    final bool isWide = WideLayout.isWide(context);
    final double sidebarW = (mq.size.width * 0.32).clamp(340.0, 460.0);
    final double wideSide = sidebarW - 32;
    final double artWidth =
        isWide ? wideSide : (photoHero ? mq.size.width : cardSide);

    // Scroll offset at which the in-page title has slid under the top bar,
    // so the bar can take the title over.
    final double rawReveal = photoHero ? photoH - topPad - 150 : cardSide + 32;
    final double titleRevealOffset = rawReveal < 120 ? 120 : rawReveal;

    final String coverUrl = firstSong?.coverUrl ?? '';
    Widget coverArt;
    if (hasCustomArtwork && customArt != null) {
      coverArt = Image.file(
        File(customArt),
        fit: BoxFit.cover,
        // Width only: giving cacheWidth and cacheHeight together resizes to
        // exactly that box and squashes non-square art.
        cacheWidth: (artWidth * dpr).round(),
        errorBuilder: (_, __, ___) =>
            const ColoredBox(color: Color(0xFF1E1E1E)),
      );
    } else if (coverUrl.isNotEmpty) {
      coverArt = AlbumArtImage(
        url: coverUrl,
        filename: firstSong?.filename,
        width: isWide ? wideSide : (photoHero ? null : cardSide),
        height: isWide ? wideSide : (photoHero ? null : cardSide),
        memCacheWidth: (artWidth * dpr).round(),
        fit: BoxFit.cover,
      );
    } else {
      coverArt = const ColoredBox(
        color: Color(0xFF1E1E1E),
        child: Center(
          child: AppIcon(AppIcons.musicNote, color: Colors.white24, size: 48),
        ),
      );
    }

    final VoidCallback? onArtworkTap = canFetchCover ? handleFetchCover : null;
    final String? artistLine =
        effectiveIsAlbum && !effectiveIsArtist && effectiveArtistName.isNotEmpty
            ? effectiveArtistName
            : null;

    // Catalogue albums are real results for this artist, so they lead the
    // carousel even when the track list only names one album.
    final bool showOnlineAlbumCards =
        widget.playlistId == null && widget.onlineAlbums.isNotEmpty;
    final bool showAlbumsBlock = showAlbumGroups || showOnlineAlbumCards;

    final Widget? albumsBlock = showAlbumsBlock
        ? Padding(
            padding: const EdgeInsets.only(top: AppTokens.s2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSectionHeader(
                  label: AppLocalizations.of(context).gradientDetailAlbums,
                  large: true,
                  actionLabel: selectedAlbum != null
                      ? AppLocalizations.of(context).gradientDetailShowAll
                      : null,
                  onActionTap: () => setState(() {
                    _selectedAlbum = null;
                    _localSort = null;
                  }),
                ),
                AlbumCardSelector(
                  allSongs: widget.songs,
                  albums: orderedAlbums,
                  albumGroups: albumGroups,
                  selected: selectedAlbum,
                  artistName: effectiveArtistName,
                  onlineAlbums: widget.onlineAlbums,
                  onOnlineAlbumTap: widget.onOpenOnlineAlbum,
                  onSelected: (album) => setState(() {
                    _selectedAlbum = album;
                    _localSort = null;
                  }),
                ),
              ],
            ),
          )
        : null;

    // An album or playlist is only its songs; the heading earns its place once
    // albums sit above them.
    final Widget songsHeader = showAlbumsBlock
        ? AppSectionHeader(
            label: selectedAlbum ??
                AppLocalizations.of(context).gradientDetailSongs,
            detail: '${visibleSongs.length}',
            large: true,
          )
        : const SizedBox(height: AppTokens.s3);

    final Widget songsSliver = visibleSongs.isEmpty
        ? SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(
                AppLocalizations.of(context).songListEmpty,
                style: TextStyle(color: Colors.white70),
              ),
            ),
          )
        : SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final Song song = visibleSongs[index];
                return SongListItem(
                  song: song,
                  accent: baseAccent,
                  playlistId: widget.playlistId,
                  heroTagPrefix: 'gradient_${widget.title}',
                  selectionScope: visibleSongs,
                  // Every song on an artist page is by that artist, so the
                  // album is the useful line.
                  subtitle: effectiveIsArtist && song.album.trim().isNotEmpty
                      ? song.album
                      : null,
                  onTap: () => audioManager.playSong(
                    song,
                    contextQueue: visibleSongs,
                    playlistId: widget.playlistId,
                    origin: _playOrigin,
                  ),
                );
              },
              childCount: visibleSongs.length,
            ),
          );

    final Widget detailInfo = _DetailInfo(
      title: widget.title,
      artistLine: artistLine,
      visibleSongs: visibleSongs,
      playlistId: widget.playlistId,
      origin: _playOrigin,
      albumCount: showAlbumGroups ? albumGroups.length : 0,
      accent: baseAccent,
    );

    final Widget hero = photoHero
        ? _PhotoHero(
            art: coverArt,
            info: detailInfo,
            height: photoH,
            scroll: _scrollOffset,
            onTap: onArtworkTap,
          )
        : _CardHero(
            art: coverArt,
            side: cardSide,
            topInset: cardTop,
            scroll: _scrollOffset,
            onTap: onArtworkTap,
          );

    // Desktop: cover, title, actions and albums pinned in a sidebar; the song
    // list gets the full height beside it.
    final double contentTop = topPad + 72;
    final Widget wideBody = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: sidebarW,
          child: SingleChildScrollView(
            padding: EdgeInsets.only(top: contentTop, bottom: 150),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  child: GestureDetector(
                    onTap: onArtworkTap,
                    child: Container(
                      width: wideSide,
                      height: wideSide,
                      decoration: BoxDecoration(
                        borderRadius: AppTokens.brLg,
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.5),
                            blurRadius: 40,
                            offset: const Offset(0, 18),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: AppTokens.brLg,
                        child: coverArt,
                      ),
                    ),
                  ),
                ),
                detailInfo,
                if (albumsBlock != null) albumsBlock,
              ],
            ),
          ),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: ProgressiveEdgeFade(
                height: 140,
                topHeight: 64,
                child: CustomScrollView(
                  controller: _scroll,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.only(top: contentTop - 24),
                    ),
                    SliverToBoxAdapter(child: songsHeader),
                    songsSliver,
                    const SliverPadding(padding: EdgeInsets.only(bottom: 150)),
                  ],
                ),
              ),
            ),
          ),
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
      child: Theme(
        data: pageTheme,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              const Positioned.fill(child: AmbientLayer()),
              if (isWide)
                wideBody
              else
                WideContentCenter(
                  // Rows ease out under the floating mini player and under the
                  // top bar instead of hard-cutting.
                  child: ProgressiveEdgeFade(
                    height: 140,
                    topHeight: 64,
                    child: CustomScrollView(
                      controller: _scroll,
                      slivers: [
                        SliverToBoxAdapter(child: hero),
                        if (!photoHero) SliverToBoxAdapter(child: detailInfo),
                        if (albumsBlock != null)
                          SliverToBoxAdapter(child: albumsBlock),
                        SliverToBoxAdapter(child: songsHeader),
                        songsSliver,
                        const SliverPadding(
                            padding: EdgeInsets.only(bottom: 150)),
                      ],
                    ),
                  ),
                ),
              // Floating top bar: glass buttons over the hero, a blurred bar
              // with the title once the hero has scrolled away.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _FloatingTopBar(
                  sortedSongs: sortedSongs,
                  title: widget.title,
                  scroll: _scrollOffset,
                  revealOffset: isWide ? 1e9 : titleRevealOffset,
                  effectiveSortOrder: effectiveSortOrder,
                  usesLocalSort: usesLocalSort,
                  canFetchCover: canFetchCover,
                  effectiveIsArtist: effectiveIsArtist,
                  effectiveIsAlbum: effectiveIsAlbum,
                  playlistId: widget.playlistId,
                  onLocalSort: (order) => setState(() => _localSort = order),
                  onFetchCover: handleFetchCover,
                  onPlaylistOptions: () => _showPlaylistOptions(context, ref),
                  onMerge: () => _onMerge(context, ref, sortedSongs),
                ),
              ),
              if (!LibraryTabScope.isEmbedded(context))
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    // The mini player keeps the colours of what is playing.
                    child: Theme(
                      data: appTheme,
                      child: const SelectionBarSlot(
                        idle: FloatingGlassMiniPlayer(),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showPlaylistOptions(BuildContext context, WidgetRef ref) {
    if (widget.playlistId == null) return;
    showAppSheet(
      context,
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetAction(
            icon: AppIcons.edit,
            label: AppLocalizations.of(context).actionRename,
            onTap: () {
              Navigator.pop(sheetContext);
              _showRenameDialog(context, ref);
            },
          ),
          AppSheetAction(
            icon: AppIcons.delete,
            label: AppLocalizations.of(context).actionDelete,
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
    if (widget.playlistId == null) return;
    final String? newName = await showAppTextPrompt(
      context,
      title: AppLocalizations.of(context).songListRenamePlaylist,
      initialValue: widget.title,
      confirmLabel: AppLocalizations.of(context).actionRename,
    );
    if (newName != null && newName != widget.title) {
      ref
          .read(userDataProvider.notifier)
          .updatePlaylistName(widget.playlistId!, newName);
    }
  }

  Future<void> _showDeleteConfirmation(
      BuildContext context, WidgetRef ref) async {
    if (widget.playlistId == null) return;
    final bool? confirmed = await showAppConfirm(
      context,
      title: AppLocalizations.of(context).songListDeletePlaylist,
      message: AppLocalizations.of(context)
          .songListDeletePlaylistConfirm(widget.title),
      confirmLabel: AppLocalizations.of(context).actionDelete,
      isDanger: true,
    );
    if (confirmed == true && context.mounted) {
      final notifier = ref.read(userDataProvider.notifier);
      final String id = widget.playlistId!;
      Navigator.pop(context);
      AnimatedRemoval.run(id, () => notifier.deletePlaylist(id));
    }
  }

  Future<void> _onMerge(
      BuildContext context, WidgetRef ref, List<Song> sortedSongs) async {
    final Map<String, Object?>? result =
        await context.pushApp<Map<String, Object?>>(
      SelectSongsScreen(
          songs: sortedSongs,
          title: AppLocalizations.of(context).songListSelectSongsToMerge),
    );
    if (result != null && context.mounted) {
      final Object? raw = result['filenames'];
      final Object? priority = result['priority'];
      if (raw is List<String> && raw.length >= 2) {
        try {
          await ref.read(userDataProvider.notifier).createMergedGroup(
                raw,
                priorityFilename: priority is String ? priority : null,
              );
          if (context.mounted) {
            appSnack(context,
                AppLocalizations.of(context).songListMergedSongs(raw.length));
          }
        } catch (e) {
          if (context.mounted) {
            appSnack(
                context, AppLocalizations.of(context).songListMergeError('$e'));
          }
        }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Heroes
// ---------------------------------------------------------------------------

/// Full-bleed artist or album art. Parallax on scroll, stretches on
/// overscroll, and dissolves into the page's own blurred backdrop (alpha, not
/// black) so the page keeps showing through as it scrolls. The title and the
/// play controls sit on the fade.
class _PhotoHero extends StatelessWidget {
  final Widget art;
  final Widget info;
  final double height;
  final ValueListenable<double> scroll;
  final VoidCallback? onTap;

  const _PhotoHero({
    required this.art,
    required this.info,
    required this.height,
    required this.scroll,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Widget photo = ShaderMask(
      blendMode: BlendMode.dstIn,
      // Smoothstep falloff ending at zero alpha: no visible start or end line.
      shaderCallback: (Rect bounds) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          Colors.white,
          for (var i = 0; i <= 8; i++)
            Colors.white.withValues(
              alpha: 1 - (i / 8) * (i / 8) * (3 - 2 * i / 8),
            ),
        ],
        stops: <double>[
          0.0,
          for (var i = 0; i <= 8; i++) 0.4 + 0.6 * i / 8,
        ],
      ).createShader(bounds),
      child: art,
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: Stack(
          // The stretched photo overflows the box while overscrolling.
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: ValueListenableBuilder<double>(
                valueListenable: scroll,
                child: photo,
                builder: (context, offset, child) {
                  final double pull = offset < 0 ? -offset : 0.0;
                  return Transform.translate(
                    // Pinned to the top while pulling, half-speed on scroll.
                    offset: Offset(0, offset < 0 ? offset : offset * 0.35),
                    child: Transform.scale(
                      scale: 1 + pull / height,
                      alignment: Alignment.topCenter,
                      child: child,
                    ),
                  );
                },
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.only(top: 56),
                // A band that fades out at both ends, so the title reads on
                // the photo without leaving an edge where the hero ends.
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Color(0x00000000),
                      Color(0x66000000),
                      Color(0x73000000),
                      Color(0x40000000),
                      Color(0x00000000),
                    ],
                    stops: <double>[0.0, 0.35, 0.6, 0.85, 1.0],
                  ),
                ),
                // The title drifts up and dissolves faster than the photo
                // parallax, so it clears before sliding under the top bar.
                child: ValueListenableBuilder<double>(
                  valueListenable: scroll,
                  child: info,
                  builder: (context, offset, child) {
                    final double t = (offset / (height * 0.45)).clamp(0.0, 1.0);
                    return Opacity(
                      opacity: 1 - Curves.easeIn.transform(t),
                      child: Transform.translate(
                        offset: Offset(0, -AppTokens.s5 * t),
                        child: child,
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centered cover card for playlists and coverless collections. Shrinks and
/// fades as the page scrolls, grows slightly when pulled down.
class _CardHero extends StatelessWidget {
  final Widget art;
  final double side;
  final double topInset;
  final ValueListenable<double> scroll;
  final VoidCallback? onTap;

  const _CardHero({
    required this.art,
    required this.side,
    required this.topInset,
    required this.scroll,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Widget card = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: side,
        height: side,
        decoration: BoxDecoration(
          borderRadius: AppTokens.brLg,
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 40,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        child: ClipRRect(borderRadius: AppTokens.brLg, child: art),
      ),
    );

    return Padding(
      padding: EdgeInsets.only(top: topInset, bottom: AppTokens.s3),
      child: Center(
        child: ValueListenableBuilder<double>(
          valueListenable: scroll,
          child: card,
          builder: (context, offset, child) {
            final double t = (offset / side).clamp(0.0, 1.0);
            final double pull =
                offset < 0 ? (-offset / side).clamp(0.0, 0.3) : 0.0;
            return Opacity(
              opacity: 1 - 0.7 * t,
              child: Transform.scale(
                scale: 1 - 0.12 * t + pull,
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Info + actions
// ---------------------------------------------------------------------------

/// What the page is and how to play it: title, artist and totals on the left,
/// shuffle and play on the right.
class _DetailInfo extends ConsumerWidget {
  final String title;
  final String? artistLine;
  final List<Song> visibleSongs;
  final String? playlistId;
  final PlayOrigin origin;
  final int albumCount;
  final Color accent;

  const _DetailInfo({
    required this.title,
    required this.artistLine,
    required this.visibleSongs,
    required this.playlistId,
    required this.origin,
    required this.albumCount,
    required this.accent,
  });

  static const double _playSize = 60;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final l10n = AppLocalizations.of(context);
    final bool enabled = visibleSongs.isNotEmpty;
    final String? artist = artistLine;
    final TextStyle quiet = AppTokens.rowSubtitle(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.gutter,
        0,
        AppTokens.gutter,
        AppTokens.s2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: PlayerTokens.nowPlayingTitle(context),
                ),
                if (artist != null && artist.isNotEmpty) ...[
                  const SizedBox(height: AppTokens.s1),
                  ClickableArtistText(
                    artist: artist,
                    style: AppTokens.rowTitle(context).copyWith(color: accent),
                    onArtistTap: (name) =>
                        songActionGoToArtistByName(context, ref, name),
                  ),
                ],
                const SizedBox(height: AppTokens.s1),
                CollectionDurationDisplay(
                  songs: visibleSongs,
                  showSongCount: true,
                  compact: true,
                  style: quiet,
                ),
                if (albumCount > 1)
                  Text(l10n.gradientDetailAlbumCount(albumCount), style: quiet),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.s3),
          AppRoundButton(
            tooltip: l10n.songListShuffle,
            icon: AppIcons.shuffle,
            onTap: enabled
                ? () => audioManager.shuffleAndPlay(visibleSongs,
                    saveSnapshot: false, origin: origin)
                : null,
          ),
          const SizedBox(width: AppTokens.s2),
          CollectionPlaybackBuilder(
            audioManager: audioManager,
            songs: visibleSongs,
            builder: (context, isCurrent, playing) => AppRoundButton(
              size: _playSize,
              solid: true,
              tooltip:
                  isCurrent && playing ? l10n.songListPause : l10n.songListPlay,
              glyphBuilder: (color) => PlayPauseMorphIcon(
                playing: isCurrent && playing,
                size: _playSize * 0.5,
                color: color,
              ),
              onTap: !enabled
                  ? null
                  : () {
                      if (isCurrent) {
                        audioManager.togglePlayPause();
                        return;
                      }
                      audioManager.replaceQueue(
                        visibleSongs,
                        playlistId: playlistId,
                        forceLinear: true,
                        clearCurrentSong: true,
                        origin: origin,
                      );
                    },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Top bar
// ---------------------------------------------------------------------------

class _FloatingTopBar extends StatelessWidget {
  final List<Song> sortedSongs;
  final String title;
  final ValueListenable<double> scroll;
  final double revealOffset;
  final SongSortOrder effectiveSortOrder;
  final bool usesLocalSort;
  final bool canFetchCover;
  final bool effectiveIsArtist;
  final bool effectiveIsAlbum;
  final String? playlistId;
  final ValueChanged<SongSortOrder> onLocalSort;
  final VoidCallback onFetchCover;
  final VoidCallback onPlaylistOptions;
  final VoidCallback onMerge;

  const _FloatingTopBar({
    required this.sortedSongs,
    required this.title,
    required this.scroll,
    required this.revealOffset,
    required this.effectiveSortOrder,
    required this.usesLocalSort,
    required this.canFetchCover,
    required this.effectiveIsArtist,
    required this.effectiveIsAlbum,
    required this.playlistId,
    required this.onLocalSort,
    required this.onFetchCover,
    required this.onPlaylistOptions,
    required this.onMerge,
  });

  /// 0 while the in-page title is still visible, 1 once the bar owns it.
  static double _reveal(double offset, double revealOffset) =>
      ((offset - (revealOffset - 60)) / 60).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final double topPad = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        // Over the hero: an eased scrim behind the glass buttons. Once the
        // hero has scrolled away: a blurred bar. Nothing blurs the photo
        // itself, only content that has actually scrolled underneath.
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder<double>(
              valueListenable: scroll,
              builder: (context, offset, _) {
                final double t = _reveal(offset, revealOffset);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (t < 1)
                      Opacity(
                        opacity: 1 - t,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: <Color>[
                                Color(0x8C000000),
                                Color(0x69000000),
                                Color(0x24000000),
                                Color(0x00000000),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (t > 0)
                      Opacity(
                        opacity: t,
                        child: ClipRect(
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                            child: const ColoredBox(color: Color(0x66000000)),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
              AppTokens.s3, topPad + AppTokens.s2, AppTokens.s3, AppTokens.s2),
          child: Row(
            children: [
              GlassCircleButton(
                icon: const AppIcon(AppIcons.arrowBack, color: Colors.white),
                tooltip: AppLocalizations.of(context).actionBack,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: IgnorePointer(
                  child: ValueListenableBuilder<double>(
                    valueListenable: scroll,
                    builder: (context, offset, _) => Opacity(
                      opacity: _reveal(offset, revealOffset),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppTokens.s3),
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: AppTokens.rowTitle(context).copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _GlassWrap(
                child: usesLocalSort
                    ? SortMenu(
                        sortOrder: effectiveSortOrder,
                        onSelected: onLocalSort,
                      )
                    : const SortMenu(),
              ),
              if (canFetchCover)
                GlassCircleButton(
                  icon: const AppIcon(AppIcons.imageSearch,
                      color: Colors.white, size: 20),
                  tooltip: effectiveIsArtist
                      ? AppLocalizations.of(context).songListFetchArtistCover
                      : (effectiveIsAlbum
                          ? AppLocalizations.of(context).songListFetchAlbumCover
                          : AppLocalizations.of(context).songListFetchCover),
                  onPressed: onFetchCover,
                ),
              if (playlistId != null)
                GlassCircleButton(
                  icon: const AppIcon(AppIcons.moreVert,
                      color: Colors.white, size: 20),
                  tooltip: AppLocalizations.of(context).songListPlaylistOptions,
                  onPressed: onPlaylistOptions,
                ),
              if (playlistId == null &&
                  !effectiveIsArtist &&
                  !effectiveIsAlbum &&
                  sortedSongs.length >= 2)
                GlassCircleButton(
                  icon: const AppIcon(AppIcons.merge,
                      color: Colors.white, size: 20),
                  tooltip: AppLocalizations.of(context).songListMergeSongs,
                  onPressed: onMerge,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Translucent circular backing for shared sort menus without editing them.
class _GlassWrap extends StatelessWidget {
  final Widget child;

  const _GlassWrap({required this.child});

  @override
  Widget build(BuildContext context) {
    // Same flat fill as [GlassCircleButton]: a backdrop blur this small is not
    // visible, but it re-reads the screen on every frame.
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: 0.38),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}
