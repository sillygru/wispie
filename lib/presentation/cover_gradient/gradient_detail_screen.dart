import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/track_positions_provider.dart';
import '../../providers/artist_album_art_provider.dart';
import '../../providers/providers.dart';
import '../../providers/selection_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/color_extraction_service.dart';
import '../../services/library_logic.dart';
import '../../services/passive_art_fetcher_service.dart';
import '../../services/track_positions.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../motion/motion.dart';
import '../components/app_chip.dart';
import '../components/app_dialog.dart';
import '../components/app_feedback.dart';
import '../components/app_icon.dart';
import '../components/app_round_button.dart';
import '../components/app_section_header.dart';
import '../components/app_sheet.dart';
import '../components/progressive_edge_fade.dart';
import '../components/song_actions.dart';
import '../routes/app_page_route.dart';
import '../routes/shell_tab_navigator.dart';
import '../screens/select_songs_screen.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_palette.dart';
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
import '../components/play_shuffle_row.dart';
import 'collection_artwork_picker.dart';
import '../../providers/browse_palette_provider.dart';
import 'floating_mini_player.dart';
import 'glass_chrome.dart';
import 'phone_detail.dart';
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

enum _ArtistTab { albums, mostPlayed, allSongs }

typedef _ArtistAlbum = ({String name, List<Song> songs, int? year});

class _GradientDetailScreenState extends ConsumerState<GradientDetailScreen>
    with SingleTickerProviderStateMixin {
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

  // What is on the page. Swiping between an artist's albums changes these.
  late String _title = widget.title;
  late List<Song> _songs = widget.songs;
  late String? _albumName = widget.albumName;
  late final ValueNotifier<String> _barTitle = ValueNotifier(_title);

  void _showAlbum(String title, List<Song> songs, String? albumName) {
    _title = title;
    _songs = songs;
    _albumName = albumName;
    _barTitle.value = title;
  }

  /// The artist's albums, oldest first, for the cover pager.
  List<_ArtistAlbum> _siblings = const [];
  Object? _siblingsKey;

  /// Artist page: the open tab and the albums whose songs are showing.
  _ArtistTab _tab = _ArtistTab.albums;
  final Set<String> _openAlbums = {};

  /// Cover picks go through the native core, so each list is asked about once.
  final Expando<DetailArt> _covers = Expando();
  List<Song> _byPlays = const [];
  Object? _byPlaysKey;

  late bool _inferredLooksLikeArtist;
  String? _selectedAlbum;
  SongSortOrder? _localSort;
  final ScrollController _scroll = ScrollController();
  // Scroll position drives the hero parallax and the top bar through this
  // notifier only. Nothing may call setState from the scroll listener:
  // that rebuilt the screen (and re-sorted the song list) on every tick.
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0);
  final ValueNotifier<double> _swipeOffCentre = ValueNotifier<double>(0);

  /// The artist header, large at 0 and compact at 1.
  late final AnimationController _compact;
  late final CurvedAnimation _compactCurve;
  bool _isCompact = false;
  Color? _detailAccent;
  bool _detailNeutral = false;
  String _paletteKey = '';
  final CollectionViewCache _view = CollectionViewCache();
  late final BrowsePaletteNotifier _browsePalette;

  @override
  void initState() {
    super.initState();
    _compact = AnimationController(
      vsync: this,
      duration: MotionTokens.standard,
    );
    _compactCurve = CurvedAnimation(
      parent: _compact,
      curve: MotionTokens.standardCurve,
      reverseCurve: MotionTokens.standardCurve.flipped,
    );
    _scroll.addListener(_onScroll);
    _browsePalette = ref.read(browsePaletteProvider.notifier);
    _refreshArtistHeuristic();
  }

  void _refreshArtistHeuristic() {
    _inferredLooksLikeArtist =
        !widget.isArtist && LibraryLogic.looksLikeArtist(_songs, _title);
  }

  @override
  void dispose() {
    // Deferred: providers can't be modified while the tree is finalizing.
    Future.microtask(() => _browsePalette.release(this));
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _scrollOffset.dispose();
    _swipeOffCentre.dispose();
    _compactCurve.dispose();
    _compact.dispose();
    _barTitle.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!mounted || !_scroll.hasClients) return;
    _scrollOffset.value = _scroll.offset;
  }

  /// Like the dock, the header changes over by itself once the page has moved
  /// a certain way, never by following the finger.
  void _onArtistMetrics(ScrollMetrics metrics) {
    if (metrics.axis != Axis.vertical) return;
    final double at = metrics.pixels;
    final bool compact = _isCompact
        ? at > ArtistMorphHeader.expandAt
        // The page must stay scrollable once the header is shorter.
        : at > ArtistMorphHeader.collapseAt &&
            metrics.maxScrollExtent >
                ArtistMorphHeader.saved + ArtistMorphHeader.collapseAt * 2;
    if (compact == _isCompact) return;
    _isCompact = compact;
    if (MotionPolicy.read(context).reduceMotion) {
      _compact.value = compact ? 1 : 0;
    } else {
      compact ? _compact.forward() : _compact.reverse();
    }
  }

  /// Keeps the way down from the dock until the header has finished with it, so
  /// the top and the bottom of the page never fold away together.
  bool _onArtistScroll(ScrollUpdateNotification notification) {
    final ScrollMetrics metrics = notification.metrics;
    _onArtistMetrics(metrics);
    return _isCompact &&
        metrics.axis == Axis.vertical &&
        (notification.scrollDelta ?? 0) > 0 &&
        (_compact.isAnimating || metrics.pixels < ArtistMorphHeader.gone);
  }

  @override
  void didUpdateWidget(covariant GradientDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title ||
        oldWidget.isArtist != widget.isArtist ||
        !identical(oldWidget.songs, widget.songs)) {
      _showAlbum(widget.title, widget.songs, widget.albumName);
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
      // Phones keep the dock in the colours of what is playing.
      if (WideLayout.isWide(context)) _browsePalette.claim(this, palette);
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
    ref.watch(trackPositionsProvider);
    final bool isWide = WideLayout.isWide(context);
    final playCounts = ref.watch(playCountsProvider);
    final lastPlayedAsync = ref.watch(lastPlayedTimestampsProvider);
    final lastPlayedTimestamps = lastPlayedAsync.asData?.value ?? const {};
    final bool inferredLooksLikeArtist = _inferredLooksLikeArtist;
    final bool looksLikeArtist = widget.isArtist || inferredLooksLikeArtist;

    final bool multiAlbumArtist = widget.playlistId == null &&
        (widget.isArtist || looksLikeArtist) &&
        !widget.isAlbum &&
        _view.hasMultipleAlbums(_songs, playCounts: playCounts);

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
                : isWide
                    ? SongSortOrder.playCount
                    : SongSortOrder.title))
        : sortOrder;

    final List<Song> sortedSongs = _view.sortSongs(
      _songs,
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
                  s.album.toLowerCase().contains(_title.toLowerCase()) ||
                  _title.toLowerCase().contains(s.album.toLowerCase()),
            ));

    final String effectiveArtistName = (widget.artistName ??
            (effectiveIsArtist
                ? _title
                : (sortedSongs.isNotEmpty ? sortedSongs.first.artist : '')))
        .trim();

    final String effectiveAlbumName = (_albumName ??
            (effectiveIsAlbum
                ? _title
                : (sortedSongs.isNotEmpty ? sortedSongs.first.album : _title)))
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
        _view.hasMultipleAlbums(_songs, playCounts: playCounts);
    final Map<String, List<Song>> albumGroups = showAlbumGroups
        ? _view.albumGroups(_songs, playCounts: playCounts)
        : const {};
    final List<String> orderedAlbums = showAlbumGroups
        ? _view.orderedAlbums(_songs, playCounts: playCounts)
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
            : _title,
        album:
            effectiveIsAlbum && !effectiveIsArtist ? effectiveAlbumName : null,
        songs: sortedSongs,
      );
    }

    final Song? firstSong = LibraryLogic.pickCoverSong(sortedSongs);
    final String? customArt = artworkPath;
    if (!isWide) {
      final DetailArt art = hasCustomArtwork
          ? (url: customArt!, filename: null)
          : (url: firstSong?.coverUrl ?? '', filename: firstSong?.filename);
      return _pageFrame(
        appTheme: appTheme,
        pageTheme: pageTheme,
        isSelectionMode: isSelectionMode,
        body: _phoneBody(
          isArtist: effectiveIsArtist,
          isAlbum: effectiveIsAlbum && !effectiveIsArtist,
          artistName: effectiveArtistName,
          art: art,
          hasPhoto: hasCustomArtwork,
          canSwipeAlbums: !widget.fromCatalogue && !streamed,
          songs: sortedSongs,
          albumGroups: albumGroups,
          playCounts: playCounts,
          accent: baseAccent,
          sortOrder: effectiveSortOrder,
          usesLocalSort: usesLocalSort,
          onFetchCover: canFetchCover ? handleFetchCover : null,
        ),
      );
    }

    final MediaQueryData mq = MediaQuery.of(context);
    final double dpr = mq.devicePixelRatio;
    final double topPad = mq.padding.top;
    final double sidebarW = (mq.size.width * 0.32).clamp(340.0, 460.0);
    final double wideSide = sidebarW - 32;
    final String coverUrl = firstSong?.coverUrl ?? '';
    Widget coverArt;
    if (hasCustomArtwork && customArt != null) {
      coverArt = Image.file(
        File(customArt),
        fit: BoxFit.cover,
        // Width only: giving cacheWidth and cacheHeight together resizes to
        // exactly that box and squashes non-square art.
        cacheWidth: (wideSide * dpr).round(),
        errorBuilder: (_, __, ___) =>
            const ColoredBox(color: Color(0xFF1E1E1E)),
      );
    } else if (coverUrl.isNotEmpty) {
      coverArt = AlbumArtImage(
        url: coverUrl,
        filename: firstSong?.filename,
        width: wideSide,
        height: wideSide,
        memCacheWidth: (wideSide * dpr).round(),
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
                  allSongs: _songs,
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
                  heroTagPrefix: 'gradient_$_title',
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
      title: _title,
      artistLine: artistLine,
      visibleSongs: visibleSongs,
      playlistId: widget.playlistId,
      origin: _playOrigin,
      albumCount: showAlbumGroups ? albumGroups.length : 0,
      accent: baseAccent,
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

    return _pageFrame(
      appTheme: appTheme,
      pageTheme: pageTheme,
      isSelectionMode: isSelectionMode,
      body: Stack(
        children: [
          wideBody,
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _FloatingTopBar(
              sortedSongs: sortedSongs,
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
        ],
      ),
    );
  }

  /// Everything around the page itself: its colours, back while selecting, and
  /// the mini player where the shell's dock is not there to carry it.
  Widget _pageFrame({
    required ThemeData appTheme,
    required ThemeData pageTheme,
    required bool isSelectionMode,
    required Widget body,
  }) {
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
              // The phone page brings its own glow, which ends on this colour.
              Positioned.fill(
                child: WideLayout.isWide(context)
                    ? const AmbientLayer()
                    : Builder(
                        builder: (context) =>
                            ColoredBox(color: context.palette.page),
                      ),
              ),
              Positioned.fill(child: body),
              if (!ShellTabScope.isEmbedded(context))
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

  // -------------------------------------------------------------------------
  // Phone
  // -------------------------------------------------------------------------

  static const double _dockClearance = 170;

  DetailArt _coverOf(List<Song> songs) => _covers[songs] ??= () {
        final song = LibraryLogic.pickCoverSong(songs);
        return (url: song?.coverUrl ?? '', filename: song?.filename);
      }();

  DetailArt _albumArt(String album, String artist, List<Song> songs) {
    final String? own =
        ref.read(artistAlbumArtProvider).getAlbumArt(album, artistName: artist);
    return own == null || own.isEmpty
        ? _coverOf(songs)
        : (url: own, filename: null);
  }

  static int? _yearOf(List<Song> songs) {
    for (final song in songs) {
      final double epoch = song.songDateEpochSec ?? 0;
      if (epoch > 0) {
        return DateTime.fromMillisecondsSinceEpoch((epoch * 1000).round()).year;
      }
    }
    return null;
  }

  static int _byYear(_ArtistAlbum a, _ArtistAlbum b) {
    const int unknown = 1 << 20;
    final int years = (a.year ?? unknown).compareTo(b.year ?? unknown);
    return years != 0 ? years : a.name.compareTo(b.name);
  }

  /// Every album by [artist], or only this one when there is nothing to swipe
  /// to. Worked out once per library.
  List<_ArtistAlbum> _albumsBy(String artist) {
    final List<Song> library = ref.watch(songsProvider).value ?? const [];
    final Object key = (library, artist, widget.albumName);
    if (_siblingsKey == key) return _siblings;
    _siblingsKey = key;
    final String name =
        (LibraryLogic.splitArtistNames(artist).firstOrNull ?? artist)
            .trim()
            .toLowerCase();
    final Map<String, bool> credited = {};
    bool isTheirs(Song song) =>
        credited[song.artist] ??= song.artist.toLowerCase().contains(name) &&
            LibraryLogic.splitArtistNames(song.artist)
                .any((part) => part.trim().toLowerCase() == name);
    final groups = name.isEmpty
        ? const <String, List<Song>>{}
        : LibraryLogic.groupSongsByAlbum([
            for (final song in library)
              if (song.isLocal && isTheirs(song)) song,
          ]);
    final String opened =
        (widget.albumName ?? widget.title).trim().toLowerCase();
    final albums = <_ArtistAlbum>[
      (name: widget.title, songs: widget.songs, year: _yearOf(widget.songs)),
      for (final entry in groups.entries)
        if (entry.key.trim().toLowerCase() case final album
            when album.isNotEmpty &&
                album != 'unknown album' &&
                album != opened)
          (name: entry.key, songs: entry.value, year: _yearOf(entry.value)),
    ]..sort(_byYear);
    return _siblings = albums;
  }

  List<Song> _mostPlayedFirst(Map<String, int> playCounts) {
    final Object key = (_songs, playCounts);
    if (_byPlaysKey == key) return _byPlays;
    _byPlaysKey = key;
    return _byPlays = LibraryLogic.sortSongs(
      _songs,
      SongSortOrder.playCount,
      playCounts: playCounts,
    );
  }

  Widget _songRow(
    Song song,
    List<Song> scope, {
    required Color accent,
    int? number,
    String? subtitle,
    PlayOrigin? origin,
  }) =>
      SongListItem(
        song: song,
        accent: accent,
        playlistId: widget.playlistId,
        heroTagPrefix: 'gradient_$_title',
        selectionScope: scope,
        trackNumber: number,
        subtitle: subtitle,
        onTap: () => ref.read(audioPlayerManagerProvider).playSong(
              song,
              contextQueue: scope,
              playlistId: widget.playlistId,
              origin: origin ?? _playOrigin,
            ),
      );

  /// The tags' own numbers when every song has one, otherwise the position.
  static List<int> _trackNumbers(List<Song> songs) {
    final numbers = [
      for (final song in songs) TrackPositions.instance.of(song).track,
    ];
    final bool usable = !numbers.contains(TrackPositions.unnumbered) &&
        numbers.toSet().length == numbers.length;
    return usable ? numbers : [for (var i = 1; i <= songs.length; i++) i];
  }

  /// Named only when it says something the page does not.
  static String? _guestLine(Song song, String artist) =>
      song.artist.trim().toLowerCase() == artist.toLowerCase()
          ? null
          : song.artist;

  Widget _phoneBody({
    required bool isArtist,
    required bool isAlbum,
    required String artistName,
    required DetailArt art,
    required bool hasPhoto,
    required bool canSwipeAlbums,
    required List<Song> songs,
    required Map<String, List<Song>> albumGroups,
    required Map<String, int> playCounts,
    required Color accent,
    required SongSortOrder sortOrder,
    required bool usesLocalSort,
    required VoidCallback? onFetchCover,
  }) {
    final List<_ArtistAlbum> albums = !isAlbum
        ? const []
        : canSwipeAlbums
            ? _albumsBy(artistName)
            : [(name: _title, songs: _songs, year: _yearOf(_songs))];
    final int index =
        math.max(0, albums.indexWhere((album) => album.name == _title));
    final List<DetailArt> covers = [
      if (!isAlbum) art,
      for (final (i, album) in albums.indexed)
        i == index ? art : _albumArt(album.name, artistName, album.songs),
    ];

    final List<Widget> slivers;
    if (isArtist) {
      slivers = _artistSlivers(
        artistName: artistName,
        art: art,
        hasPhoto: hasPhoto,
        songs: songs,
        albumGroups: albumGroups,
        playCounts: playCounts,
        accent: accent,
      );
    } else if (isAlbum) {
      slivers = _albumSlivers(
        artistName: artistName,
        albums: albums,
        index: index,
        covers: covers,
        songs: songs,
        accent: accent,
      );
    } else {
      slivers = [
        SliverToBoxAdapter(
          child: Column(
            children: [
              SizedBox(height: DetailMetrics.barBottom(context)),
              DetailCover(art: art, size: DetailMetrics.cover),
              DetailTitle(
                title: _title,
                line: CollectionDurationDisplay(
                  songs: songs,
                  showSongCount: true,
                  compact: true,
                  style: AppTokens.rowSubtitle(context).copyWith(fontSize: 15),
                ),
              ),
              _actions(songs),
            ],
          ),
        ),
        _songSliver(songs, (song, _) => _songRow(song, songs, accent: accent)),
      ];
    }

    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: DetailGlow(
            urls: [for (final cover in covers) cover.url],
            index: index,
            offCentre: _swipeOffCentre,
            scroll: _scrollOffset,
          ),
        ),
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) {
            if (isArtist) _onArtistMetrics(n.metrics);
            return false;
          },
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (n) => isArtist && _onArtistScroll(n),
            child: CustomScrollView(
              controller: _scroll,
              slivers: [
                ...slivers,
                const SliverPadding(
                  padding: EdgeInsets.only(bottom: _dockClearance),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: DetailBar(
            title: _barTitle,
            scroll: _scrollOffset,
            revealAt: isArtist
                ? ArtistMorphHeader.nameGone
                : DetailMetrics.cover + AppTokens.s6,
            gate: isArtist ? _compactCurve : null,
            onOptions: () => _showOptions(
              songs: songs,
              sortOrder: sortOrder,
              usesLocalSort: usesLocalSort,
              onFetchCover: onFetchCover,
              fetchLabel: isArtist
                  ? context.l10n.songListFetchArtistCover
                  : isAlbum
                      ? context.l10n.songListFetchAlbumCover
                      : context.l10n.songListFetchCover,
              canMerge: widget.playlistId == null &&
                  !isArtist &&
                  !isAlbum &&
                  songs.length >= 2,
            ),
          ),
        ),
      ],
    );
  }

  Widget _actions(List<Song> songs) => DetailActions(
        child: PlayShuffleRow(
          songs: songs,
          playlistId: widget.playlistId,
          origin: _playOrigin,
        ),
      );

  Widget _songSliver(
    List<Song> songs,
    Widget Function(Song song, int index) row,
  ) =>
      songs.isEmpty
          ? SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Text(
                  context.l10n.songListEmpty,
                  style: AppTokens.rowSubtitle(context),
                ),
              ),
            )
          : SliverList.builder(
              itemCount: songs.length,
              itemBuilder: (context, index) => row(songs[index], index),
            );

  List<Widget> _albumSlivers({
    required String artistName,
    required List<_ArtistAlbum> albums,
    required int index,
    required List<DetailArt> covers,
    required List<Song> songs,
    required Color accent,
  }) {
    final List<int> numbers = _trackNumbers(songs);

    return [
      SliverToBoxAdapter(
        child: Column(
          children: [
            SizedBox(height: DetailMetrics.barBottom(context)),
            AlbumCoverPager(
              key: ValueKey(albums.length),
              covers: covers,
              initialIndex: index,
              offCentre: _swipeOffCentre,
              // Name and songs are faded out here, so the change is not seen.
              onNearest: (i) {
                final album = albums[i];
                if (album.name == _title) return;
                setState(() {
                  _showAlbum(album.name, album.songs, album.name);
                  _localSort = null;
                });
              },
            ),
            SwipeFade(
              offCentre: _swipeOffCentre,
              child: ValueListenableBuilder<String>(
                valueListenable: _barTitle,
                builder: (context, title, _) {
                  final int? year = albums
                      .where((album) => album.name == title)
                      .firstOrNull
                      ?.year;
                  return DetailTitle(
                    title: context.l10n.albumLabel(title),
                    artist: artistName,
                    onArtistTap: (name) => songActionGoToArtistByName(
                      context,
                      ref,
                      name,
                      remote: widget.fromCatalogue,
                    ),
                    fact: year == null ? null : '$year',
                  );
                },
              ),
            ),
            _actions(songs),
          ],
        ),
      ),
      SwipeFade.sliver(
        offCentre: _swipeOffCentre,
        child: _songSliver(
          songs,
          (song, i) => _songRow(
            song,
            songs,
            accent: accent,
            number: numbers[i],
            subtitle: _guestLine(song, artistName),
          ),
        ),
      ),
    ];
  }

  List<Widget> _artistSlivers({
    required String artistName,
    required DetailArt art,
    required bool hasPhoto,
    required List<Song> songs,
    required Map<String, List<Song>> albumGroups,
    required Map<String, int> playCounts,
    required Color accent,
  }) {
    final l10n = context.l10n;
    final List<Song> byPlays = _mostPlayedFirst(playCounts);
    final List<Song> mostPlayed = byPlays
        .where((song) => (playCounts[song.filename] ?? song.playCount) > 0)
        .take(_mostPlayedCount)
        .toList();
    final List<_ArtistAlbum> albums = [
      for (final entry in albumGroups.entries)
        (name: entry.key, songs: entry.value, year: _yearOf(entry.value)),
    ]..sort((a, b) {
        // Newest first, with the undated ones at the end.
        if (a.year == null || b.year == null) return _byYear(a, b);
        return a.year == b.year ? _byYear(a, b) : b.year!.compareTo(a.year!);
      });
    final online = widget.onlineAlbums;
    final int albumCount = online.isEmpty ? albums.length : online.length;
    final List<_ArtistTab> tabs = [
      if (albumCount > 0) _ArtistTab.albums,
      if (mostPlayed.isNotEmpty) _ArtistTab.mostPlayed,
      _ArtistTab.allSongs,
    ];
    final _ArtistTab tab = tabs.contains(_tab) ? _tab : tabs.last;
    final String songCount = l10n.queueSongCount(_songs.length);

    return [
      SliverToBoxAdapter(
        child: ArtistMorphHeader(
          name: l10n.artistLabel(_title),
          facts: albumCount == 0
              ? songCount
              : l10n.detailFactPair(
                  l10n.gradientDetailAlbumCount(albumCount),
                  songCount,
                ),
          scroll: _scrollOffset,
          compact: _compactCurve,
          photo: hasPhoto
              ? DetailCover(art: art, size: DetailMetrics.cover)
              : CoverFan(
                  covers: [
                    art,
                    for (final album in albums)
                      if (_albumArt(album.name, artistName, album.songs)
                          case final cover
                          when cover.url.isNotEmpty && cover.url != art.url)
                        cover,
                  ],
                ),
        ),
      ),
      SliverToBoxAdapter(child: _actions(byPlays)),
      if (tabs.length > 1)
        SliverToBoxAdapter(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(
              AppTokens.gutter,
              0,
              AppTokens.gutter,
              AppTokens.s2,
            ),
            child: Row(
              spacing: AppTokens.s2,
              children: [
                for (final choice in tabs)
                  AppChip(
                    label: switch (choice) {
                      _ArtistTab.albums => l10n.gradientDetailAlbums,
                      _ArtistTab.mostPlayed => l10n.detailMostPlayed,
                      _ArtistTab.allSongs => l10n.detailAllSongs,
                    },
                    selected: choice == tab,
                    onTap: () => setState(() => _tab = choice),
                  ),
              ],
            ),
          ),
        ),
      switch (tab) {
        _ArtistTab.albums => SliverList.builder(
            itemCount: online.length + albums.length,
            itemBuilder: (context, index) {
              if (index < online.length) {
                final album = online[index];
                return ArtistAlbumRow(
                  key: ValueKey('online_${album.id}'),
                  title: album.title,
                  facts: album.subtitle,
                  art: (url: album.coverUrl ?? '', filename: null),
                  onTap: () => widget.onOpenOnlineAlbum?.call(album),
                );
              }
              return _localAlbum(
                albums[index - online.length],
                artistName: artistName,
                accent: accent,
              );
            },
          ),
        _ArtistTab.mostPlayed => _songSliver(
            mostPlayed,
            (song, _) => _songRow(
              song,
              mostPlayed,
              accent: accent,
              subtitle: _albumLine(song),
            ),
          ),
        _ArtistTab.allSongs => _songSliver(
            songs,
            (song, _) => _songRow(
              song,
              songs,
              accent: accent,
              subtitle: _albumLine(song),
            ),
          ),
      },
    ];
  }

  static const int _mostPlayedCount = 20;

  /// Every song on an artist page is by that artist, so the album is the useful
  /// line.
  static String? _albumLine(Song song) =>
      song.album.trim().isEmpty ? null : song.album;

  Widget _localAlbum(
    _ArtistAlbum album, {
    required String artistName,
    required Color accent,
  }) {
    final l10n = context.l10n;
    final bool open = _openAlbums.contains(album.name);
    final String count = l10n.queueSongCount(album.songs.length);
    final List<Song> songs = open
        ? LibraryLogic.sortSongs(album.songs, SongSortOrder.songDateOldNew)
        : album.songs;
    final List<int> numbers = _trackNumbers(songs);
    return ArtistAlbumRow(
      key: ValueKey('album_${album.name}'),
      title: l10n.albumLabel(album.name),
      facts: album.year == null
          ? count
          : l10n.detailFactPair('${album.year}', count),
      art: _albumArt(album.name, artistName, album.songs),
      songs: songs,
      open: open,
      onTap: () => setState(
        () =>
            open ? _openAlbums.remove(album.name) : _openAlbums.add(album.name),
      ),
      playButton: CollectionPlayAction.round(
        songs: songs,
        origin: PlayOrigin.album,
        solid: open,
      ),
      songBuilder: (song, i) => _songRow(
        song,
        songs,
        accent: accent,
        number: numbers[i],
        subtitle: _guestLine(song, artistName),
        origin: PlayOrigin.album,
      ),
    );
  }

  void _showOptions({
    required List<Song> songs,
    required SongSortOrder sortOrder,
    required bool usesLocalSort,
    required VoidCallback? onFetchCover,
    required String fetchLabel,
    required bool canMerge,
  }) {
    final l10n = context.l10n;
    showAppSheet(
      context,
      builder: (sheetContext) {
        VoidCallback closing(VoidCallback action) => () {
              Navigator.pop(sheetContext);
              action();
            };
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSheetAction(
              icon: AppIcons.sort,
              label: l10n.sortBy,
              description: SortMenu.labelOf(context, sortOrder),
              onTap: closing(() => _showSortSheet(sortOrder, usesLocalSort)),
            ),
            if (onFetchCover != null)
              AppSheetAction(
                icon: AppIcons.imageSearch,
                label: fetchLabel,
                onTap: closing(onFetchCover),
              ),
            if (canMerge)
              AppSheetAction(
                icon: AppIcons.merge,
                label: l10n.songListMergeSongs,
                onTap: closing(() => _onMerge(context, ref, songs)),
              ),
            if (widget.playlistId != null) ...[
              AppSheetAction(
                icon: AppIcons.edit,
                label: l10n.actionRename,
                onTap: closing(() => _showRenameDialog(context, ref)),
              ),
              AppSheetAction(
                icon: AppIcons.delete,
                label: l10n.actionDelete,
                isDanger: true,
                onTap: closing(() => _showDeleteConfirmation(context, ref)),
              ),
            ],
          ],
        );
      },
    );
  }

  void _showSortSheet(SongSortOrder current, bool usesLocalSort) {
    showAppSheet(
      context,
      title: context.l10n.sortBy,
      builder: (sheetContext) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final order in SortMenu.orders)
              AppSheetAction(
                icon: AppIcons.sort,
                label: SortMenu.labelOf(context, order),
                trailing: order == current
                    ? AppIcon(AppIcons.tick, color: context.palette.ink)
                    : null,
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (!usesLocalSort) {
                    ref.read(settingsProvider.notifier).setSortOrder(order);
                  }
                  // The order is only visible in the full list.
                  setState(() {
                    _tab = _ArtistTab.allSongs;
                    if (usesLocalSort) _localSort = order;
                  });
                },
              ),
          ],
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
      initialValue: _title,
      confirmLabel: AppLocalizations.of(context).actionRename,
    );
    if (newName != null && newName != _title) {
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
      message:
          AppLocalizations.of(context).songListDeletePlaylistConfirm(_title),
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
          CollectionPlayAction.round(
            songs: visibleSongs,
            playlistId: playlistId,
            origin: origin,
            solid: true,
            size: _playSize,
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

  @override
  Widget build(BuildContext context) {
    final double topPad = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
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
              const Spacer(),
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
