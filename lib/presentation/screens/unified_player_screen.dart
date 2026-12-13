import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PaintingContextCallback;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/audio_player_manager.dart';
import '../../services/display_refresh_service.dart';
import '../../services/power_state_service.dart';
import '../../services/screen_wake_lock_service.dart';
import '../../services/sleep_timer_service.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../components/app_icon.dart';
import '../components/player_segmented_pill.dart';
import '../components/song_actions.dart';
import '../components/transport_controls.dart';
import '../cover_gradient/full_bleed_player_screen.dart';
import '../player_panel/player_morph.dart';
import '../player_panel/player_panel.dart';
import '../routes/app_page_route.dart';
import '../tokens/app_icons.dart';
import '../tokens/player_tokens.dart';
import '../utils/wide_layout.dart';
import '../components/track_progress_bar.dart';
import '../motion/motion.dart';
import '../motion/player_motion_ensemble.dart';
import '../widgets/beat_cover_glow.dart';
import '../widgets/beat_particle_field.dart';
import '../widgets/blurred_background.dart';
import '../widgets/clickable_artist_text.dart';
import '../widgets/player_motion.dart';
import '../widgets/smooth_color_builder.dart';
import '../widgets/song_options_menu.dart';
import 'player/lyrics_pane.dart';
import 'player/now_playing_pane.dart';
import 'player/queue_pane.dart';
import 'sleep_timer_screen.dart';

enum PlayerPane { lyrics, player, queue }

/// The unified player: Lyrics ◀ Player ▶ Queue.
///
/// This shell owns *all* the chrome — the cover backdrop, the header, the
/// segmented pill and the transport dock. The three panes render content only.
/// That split is deliberate: the panes cannot drift apart stylistically because
/// they no longer own the pieces that would let them.
class UnifiedPlayerScreen extends ConsumerStatefulWidget {
  final PlayerPane initialPane;

  /// Opens the Queue pane directly on its History segment.
  final bool queueShowsHistory;

  const UnifiedPlayerScreen({
    super.key,
    this.initialPane = PlayerPane.player,
    this.queueShowsHistory = false,
  });

  @override
  ConsumerState<UnifiedPlayerScreen> createState() =>
      _UnifiedPlayerScreenState();
}

class _UnifiedPlayerScreenState extends ConsumerState<UnifiedPlayerScreen>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        RouteSettledMixin<UnifiedPlayerScreen> {
  static const String _wakeLockReason = 'unified_player_lyrics';

  late final PageController _pageController;

  /// Drives every beat-reactive element on this screen. Owned by the shell so
  /// the cover and the particle field share one ticker and one playhead clock
  /// rather than each running their own. Wrapped in the ensemble so the
  /// ensemble's single scheduler is the seam — one budget, N consumers.
  late final PlayerMotionController _motion;
  late final PlayerMotionEnsemble _ensemble;

  /// Continuous page position, so the pill thumb tracks the swipe rather than
  /// snapping once the page settles.
  final ValueNotifier<double> _pagePosition = ValueNotifier(0);

  /// Position of the Lyrics/Queue switch on wide windows. The wide layout has
  /// no PageView to drive it, so this is set directly on tap.
  final ValueNotifier<double> _landscapePosition = ValueNotifier(0);

  /// Whether the Now Playing pane is the one being looked at. The panes are kept
  /// alive across swipes, which is right for state but wrong for a video
  /// decoder — it would keep running behind the Lyrics or Queue pane.
  final ValueNotifier<bool> _nowPlayingVisible = ValueNotifier(false);
  final ValueNotifier<bool> _lyricsVisible = ValueNotifier(false);

  /// True while the pager carries a pane across the screen: the panes and the
  /// decorative layers are paused so the swipe moves cached rasters.
  final ValueNotifier<bool> _paneMoving = ValueNotifier(false);

  /// Let the glow layer locate the artwork inside the pane, and convert it into
  /// the shell's coordinates. The glow is painted up here so it can spill past
  /// the pane, which clips.
  // Shared with the panel, which flies the artwork in from the dock's bar.
  final GlobalKey _coverKey = PlayerCoverAnchor.panelKey;
  final GlobalKey _shellKey = GlobalKey(debugLabel: 'player shell');

  late int _pane;
  bool _wakeLockHeld = false;
  bool _appActive = true;

  /// Right-column tab on wide windows: 0 is Lyrics, 1 is Queue. Seeded from
  /// the opening pane so a deep link into Queue lands on Queue.
  late int _landscapeTab;

  /// Last layout branch taken in [_buildBody]. Lets [_syncWakeLock] know
  /// whether the lyrics selection lives in the PageView or the wide tab.
  bool _showingWide = false;

  /// Mirrors the OS "remove animations" accessibility switch. When it is on,
  /// every self-driven animation on this screen stops — the beat motion, the
  /// mote field and the backdrop spin — regardless of what the appearance
  /// settings say. The user has already told the system what they want.
  bool _reduceMotion = false;

  /// Guards against a slow analysis landing after the user has skipped on.
  String? _beatMapFilename;
  int _beatMapToken = 0;
  StreamSubscription<String>? _beatMapSub;
  late final AudioPlayerManager _manager;

  @override
  void initState() {
    super.initState();
    _pane = widget.initialPane.index;
    _pagePosition.value = _pane.toDouble();
    _landscapeTab = switch (widget.initialPane) {
      PlayerPane.queue => 1,
      _ => 0,
    };
    _landscapePosition.value = _landscapeTab.toDouble();
    _nowPlayingVisible.value = _isNowPlayingVisible(_pagePosition.value);
    _lyricsVisible.value = _isLyricsVisible(_pagePosition.value);
    _pageController = PageController(initialPage: _pane);
    _pageController.addListener(_onPageScroll);

    WidgetsBinding.instance.addObserver(this);

    _manager = ref.read(audioPlayerManagerProvider);
    _motion = PlayerMotionController(player: _manager.player)..attach(this);
    _ensemble = PlayerMotionEnsemble(controller: _motion);
    _manager.currentSongNotifier.addListener(_onSongChanged);
    _manager.playingNotifier.addListener(_syncWakeLock);
    _manager.playingNotifier.addListener(_syncRefresh);
    PowerStateService.instance.powerSave.addListener(_syncMotionSettings);
    PowerStateService.instance.powerSave.addListener(_syncRefresh);
    // A streamed track becomes decodable only once its download finishes, so
    // its map can land long after this screen stopped waiting for one.
    _beatMapSub = ref
        .read(beatAnalysisServiceProvider)
        .analyzedFilenames
        .listen(_onBeatMapReady);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncWakeLock();
      _syncMotionSettings();
      _syncRefresh();
      _onSongChanged();
    });
    DisplayRefreshService.instance.enterPlayer(
      powerSave: PowerStateService.instance.powerSave.value,
    );
  }

  @override
  void dispose() {
    DisplayRefreshService.instance.leavePlayer();
    WidgetsBinding.instance.removeObserver(this);
    _beatMapSub?.cancel();
    _manager.currentSongNotifier.removeListener(_onSongChanged);
    _manager.playingNotifier.removeListener(_syncWakeLock);
    _manager.playingNotifier.removeListener(_syncRefresh);
    PowerStateService.instance.powerSave.removeListener(_syncMotionSettings);
    PowerStateService.instance.powerSave.removeListener(_syncRefresh);
    _ensemble.dispose();
    _pageController.removeListener(_onPageScroll);
    _pageController.dispose();
    _pagePosition.dispose();
    _landscapePosition.dispose();
    _nowPlayingVisible.dispose();
    _lyricsVisible.dispose();
    _paneMoving.dispose();
    _releaseWakeLock();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MotionPolicy.of(context).reduceMotion;
    if (reduceMotion == _reduceMotion) return;
    _reduceMotion = reduceMotion;
    // Deferred: this runs inside the build phase, and the motion setters notify
    // the painters listening to them.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncMotionSettings();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // Backgrounded means nobody is watching: stop every visual and lyric
    // listener rather than animating a screen that is not on.
    _appActive = state == AppLifecycleState.resumed;
    _motion.appActive = _appActive;
    if (_appActive) {
      _syncPaneVisibility();
      _syncRefresh();
      _syncWakeLock();
      if (_motion.beatMap == null) {
        _onSongChanged();
      }
    } else {
      _nowPlayingVisible.value = false;
      _lyricsVisible.value = false;
      // A swipe cut short by the app going away never reports its end.
      _setPaneMoving(false);
      DisplayRefreshService.instance.leavePlayer();
      _releaseWakeLock();
    }
  }

  /// Single place that maps layout state onto the visibility notifiers, so the
  /// portrait PageView and the wide side-by-side layout cannot disagree about
  /// whether video may decode or lyrics may sync.
  void _syncPaneVisibility() {
    if (!_appActive) {
      _nowPlayingVisible.value = false;
      _lyricsVisible.value = false;
      return;
    }
    if (_showingWide) {
      _nowPlayingVisible.value = true;
      _lyricsVisible.value = _landscapeTab == 0;
      return;
    }
    _nowPlayingVisible.value = _isNowPlayingVisible(_pagePosition.value);
    _lyricsVisible.value = _isLyricsVisible(_pagePosition.value);
  }

  /// Loads the beat map for whatever is now playing.
  ///
  /// Reads the cache first so an already-analysed track locks on instantly;
  /// only falls through to analysis when there is nothing cached, during which
  /// the motion layer breathes rather than sitting still.
  Future<void> _onSongChanged() async {
    if (!mounted) return;
    final song = _manager.currentSongNotifier.value;
    if (song == null) {
      _beatMapFilename = null;
      _motion.beatMap = null;
      return;
    }
    unawaited(
      ref.read(userDataProvider.notifier).enrichRemoteSongMetadata(song),
    );
    if (song.filename == _beatMapFilename && _motion.beatMap != null) return;

    _beatMapFilename = song.filename;
    final token = ++_beatMapToken;
    _motion.beatMap = null;

    if (!mounted) return;
    final service = ref.read(beatAnalysisServiceProvider);
    final cached = await service.readCached(song.filename);
    if (!mounted || token != _beatMapToken) return;
    if (cached != null) {
      _motion.beatMap = cached;
      return;
    }

    // Analysis is heavy: let the sheet finish opening first, or the decode
    // competes with the transition for the frame budget.
    await whenRouteSettled();
    if (!mounted || token != _beatMapToken) return;

    final analyzed = await service.analyzeSong(song);
    if (!mounted || token != _beatMapToken) return;
    _motion.beatMap = analyzed;
  }

  /// Picks up a map that finished analysing for the track already playing.
  void _onBeatMapReady(String filename) {
    if (!mounted || filename != _beatMapFilename) return;
    unawaited(_onSongChanged());
  }

  void _syncMotionSettings() {
    if (!mounted) return;
    final settings = ref.read(settingsProvider);
    _motion
      ..powerSave = PowerStateService.instance.powerSave.value
      ..enabled = !_reduceMotion &&
          (settings.beatReactiveCoverEnabled ||
              settings.beatReactiveParticlesEnabled)
      ..coverIntensity = settings.coverMotionIntensity
      ..particleIntensity = settings.particleMotionIntensity
      ..coverCustomIntensity = settings.coverMotionCustomIntensity
      ..particleCustomIntensity = settings.particleMotionCustomIntensity
      ..latencyMs = settings.playerMotionLatencyMs;
  }

  /// Under a full page of slack, so a settled neighbouring pane always counts as
  /// hidden while an overscroll or a bounce does not.
  bool _isNowPlayingVisible(double page) =>
      (page - PlayerPane.player.index).abs() <= 0.6;

  bool _isLyricsVisible(double page) =>
      (page - PlayerPane.lyrics.index).abs() <= 0.6;

  void _setPaneMoving(bool moving) {
    if (_paneMoving.value == moving) return;
    _paneMoving.value = moving;
    _motion.visualHold = moving;
  }

  /// Only the pager's own scroll: the panes scroll underneath it.
  bool _onPagerNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      _setPaneMoving(true);
    } else if (notification is ScrollEndNotification) {
      _setPaneMoving(false);
    }
    return false;
  }

  void _onPageScroll() {
    final page = _pageController.page;
    if (page == null) return;
    final prev = _pagePosition.value;
    _pagePosition.value = page;
    if (!_showingWide) {
      _nowPlayingVisible.value = _appActive && _isNowPlayingVisible(page);
      _lyricsVisible.value = _appActive && _isLyricsVisible(page);
    }

    // Boost to 120Hz while actively swiping (Tested on LTPS panels, should work on LTPO too).
    if ((page - prev).abs() > 0.005 && _appActive) {
      DisplayRefreshService.instance.boost120();
    }

    // Deliberately no setState: nothing in build() depends on _pane, and
    // rebuilding the shell mid-swipe would re-render the backdrop and dock,
    // which is exactly the flicker the pinned-chrome layout exists to avoid.
    final settled = page.round();
    if (settled != _pane) {
      _pane = settled;
      _syncWakeLock();
    }
  }

  void _syncRefresh() {
    if (!_appActive || !mounted) return;
    DisplayRefreshService.instance.enterPlayer(
      powerSave: PowerStateService.instance.powerSave.value,
    );
  }

  /// Holds the screen awake only while the Lyrics pane is showing, the
  /// setting is on, and playback is active. The service is reason-counted, so
  /// acquire/release must stay balanced — [_wakeLockHeld] is what guarantees
  /// that.
  void _syncWakeLock() {
    if (!_appActive || !mounted) return;
    final playing = _manager.playingNotifier.value;
    final lyricsSelected =
        _showingWide ? _landscapeTab == 0 : _pane == PlayerPane.lyrics.index;
    final wanted = lyricsSelected &&
        ref.read(settingsProvider).keepScreenAwakeOnLyrics &&
        playing;

    if (wanted && !_wakeLockHeld) {
      _wakeLockHeld = true;
      ScreenWakeLockService.instance.acquire(_wakeLockReason);
    } else if (!wanted && _wakeLockHeld) {
      _releaseWakeLock();
    }
  }

  void _releaseWakeLock() {
    if (!_wakeLockHeld) return;
    _wakeLockHeld = false;
    ScreenWakeLockService.instance.release(_wakeLockReason);
  }

  void _goToPane(int index) {
    DisplayRefreshService.instance.boost120();
    _pageController.animateToPage(
      index,
      duration: PlayerTokens.dPaneSwitch,
      curve: PlayerTokens.cPaneSwitch,
    );
  }

  void _selectLandscapeTab(int index) {
    if (index == _landscapeTab) return;
    setState(() => _landscapeTab = index);
    _landscapePosition.value = index.toDouble();
    _syncPaneVisibility();
    _syncWakeLock();
  }

  // The panel owns the motion; this screen only reports the finger. Drags start
  // from the touch point, so the surface follows the first pixel instead of
  // waiting for the touch slop to be crossed.
  PlayerPanelController? get _panel => PlayerPanel.controller;

  void _onDismissDragStart(DragStartDetails details) =>
      _panel?.dragStart(details);

  void _onDismissDragUpdate(DragUpdateDetails details) =>
      _panel?.dragUpdate(details);

  void _onDismissDragEnd(DragEndDetails details) =>
      _panel?.dragEnd(velocity: details.primaryVelocity ?? 0);

  void _onDismissDragCancel() => _panel?.dragCancel();

  @override
  Widget build(BuildContext context) {
    // Full-bleed variant: single flag check, old output untouched when off.
    final bool useFullBleed = ref.watch(
      settingsProvider.select((s) => s.fullBleedDesignEnabled),
    );
    if (useFullBleed) {
      return FullBleedPlayerScreen(
        initialPane: widget.initialPane,
        queueShowsHistory: widget.queueShowsHistory,
      );
    }
    final themeState = ref.watch(themeProvider);
    // Lifted once here and passed down, so every pane shares one legible accent
    // rather than each deciding how to cope with a near-black cover palette.
    final accent =
        themeState.trackColor ?? Theme.of(context).colorScheme.primary;

    ref.listen(
      settingsProvider.select((s) => s.keepScreenAwakeOnLyrics),
      (_, __) => _syncWakeLock(),
    );

    ref.listen(
      settingsProvider.select(
        (s) => (
          s.beatReactiveCoverEnabled,
          s.beatReactiveParticlesEnabled,
          s.coverMotionIntensity,
          s.particleMotionIntensity,
          s.coverMotionCustomIntensity,
          s.particleMotionCustomIntensity,
          s.playerMotionLatencyMs,
        ),
      ),
      (_, __) => _syncMotionSettings(),
    );

    return Theme(
      data: AppTheme.getPlayerTheme(themeState),
      child: Builder(
        builder: (context) => CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                PlayerPanel.close(),
          },
          child: Focus(
              autofocus: true,
              child: Scaffold(
                backgroundColor: Colors.transparent,
                body: ValueListenableBuilder<Song?>(
                  valueListenable:
                      ref.watch(audioPlayerManagerProvider).currentSongNotifier,
                  builder: (context, song, _) {
                    if (song == null) return _buildEmptyState(context);
                    return _buildBody(context, song, accent);
                  },
                ),
              )),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.music_note_rounded,
              size: 48,
              color: Colors.white.withValues(alpha: PlayerTokens.aTertiary),
            ),
            const SizedBox(height: PlayerTokens.s3),
            Text(context.l10n.playerNothingPlaying,
                style: PlayerTokens.paneTitle(context)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, Song song, Color accent) {
    final swipePanes =
        ref.watch(settingsProvider.select((s) => s.playerSwipeChangesPane));
    final showParticles = !_reduceMotion &&
        ref.watch(
            settingsProvider.select((s) => s.beatReactiveParticlesEnabled));
    final showGlow = !_reduceMotion &&
        ref.watch(settingsProvider.select((s) => s.beatReactiveCoverEnabled));
    final isWide = WideLayout.isWide(context);
    if (isWide != _showingWide) {
      _showingWide = isWide;
      // Deferred: notifiers fan out to painters and lyric listeners.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _syncPaneVisibility();
          _syncWakeLock();
        }
      });
    }

    return Stack(
      key: _shellKey,
      children: [
        // Backdrop — built outside the PageView so swiping never re-blurs it.
        Positioned.fill(
          child: _PlayerBackdrop(
            song: song,
            accent: accent,
            allowSpin: !_reduceMotion,
          ),
        ),
        // Above the backdrop but below the content column, so the glow bleeds
        // across the whole screen while the pill, title and dock stay crisp on
        // top of it.
        if (showGlow)
          Positioned.fill(
            child: ValueListenableBuilder<bool>(
              valueListenable: _nowPlayingVisible,
              child: BeatCoverGlow(
                controller: _motion,
                coverKey: _coverKey,
                shellKey: _shellKey,
                accent: accent,
              ),
              builder: (context, visible, child) {
                if (!visible || child == null) return const SizedBox.shrink();
                return child;
              },
            ),
          ),
        // Chrome, so the field carries across all three panes rather than
        // living inside one of them.
        if (showParticles)
          Positioned.fill(
            child: BeatParticleField(controller: _motion, accent: accent),
          ),
        SafeArea(
          child: isWide
              ? _buildWideContent(context, song, accent)
              : Column(
                  children: [
                    _buildHeader(context, song),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      dragStartBehavior: DragStartBehavior.down,
                      onVerticalDragStart: _onDismissDragStart,
                      onVerticalDragUpdate: _onDismissDragUpdate,
                      onVerticalDragEnd: _onDismissDragEnd,
                      onVerticalDragCancel: _onDismissDragCancel,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: PlayerTokens.s5,
                          vertical: PlayerTokens.s2,
                        ),
                        child: PlayerSegmentedPill(
                          labels: [
                            context.l10n.settingsPageLyricsTitle,
                            context.l10n.playerPanePlayer,
                            context.l10n.playerPaneQueue,
                          ],
                          position: _pagePosition,
                          onSelected: _goToPane,
                          accent: accent,
                        ),
                      ),
                    ),
                    Expanded(
                      // A panel's switch to 120Hz takes a few frames, so it is
                      // requested on touch rather than once the page moves.
                      child: Listener(
                        onPointerDown: (_) =>
                            DisplayRefreshService.instance.boost120(),
                        child: NotificationListener<ScrollNotification>(
                          onNotification: _onPagerNotification,
                          child: PageView(
                            controller: _pageController,
                            // Tracks mode hands horizontal swipes to the cover's
                            // track switcher and navigates panes by the pill only.
                            physics: swipePanes
                                ? const ClampingScrollPhysics()
                                : const NeverScrollableScrollPhysics(),
                            children: [
                              _FrozenWhileMoving(
                                paused: _paneMoving,
                                snapshot: true,
                                child: LyricsPane(
                                  song: song,
                                  accent: accent,
                                  paneVisible: _lyricsVisible,
                                ),
                              ),
                              _FrozenWhileMoving(
                                paused: _paneMoving,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  dragStartBehavior: DragStartBehavior.down,
                                  onVerticalDragStart: _onDismissDragStart,
                                  onVerticalDragUpdate: _onDismissDragUpdate,
                                  onVerticalDragEnd: _onDismissDragEnd,
                                  onVerticalDragCancel: _onDismissDragCancel,
                                  child: NowPlayingPane(
                                    song: song,
                                    accent: accent,
                                    motion: _motion,
                                    coverKey: _coverKey,
                                    paneVisible: _nowPlayingVisible,
                                  ),
                                ),
                              ),
                              _FrozenWhileMoving(
                                paused: _paneMoving,
                                snapshot: true,
                                child: QueuePane(
                                  accent: accent,
                                  initialShowHistory: widget.queueShowsHistory,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    _TransportDock(song: song, accent: accent),
                  ],
                ),
        ),
      ],
    );
  }

  /// Wide-window arrangement: cover and transport pinned left, Lyrics/Queue
  /// tabbed on the right. Reuses the same panes as portrait, so playback,
  /// motion and glow wiring stay untouched. The cover column shrinks below
  /// [WideLayout.playerSideWidth] on small-landscape tablets so the queue
  /// keeps enough room for its rows and drag targets.
  Widget _buildWideContent(BuildContext context, Song song, Color accent) {
    return Column(
      children: [
        _buildWideHeader(context, song, accent),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final sideWidth = (constraints.maxWidth * 0.4).clamp(
                320.0,
                WideLayout.playerSideWidth * 1.3,
              );
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: sideWidth,
                    child: Column(
                      children: [
                        Expanded(
                          child: NowPlayingPane(
                            song: song,
                            accent: accent,
                            motion: _motion,
                            coverKey: _coverKey,
                            paneVisible: _nowPlayingVisible,
                          ),
                        ),
                        _TransportDock(song: song, accent: accent),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: PlayerTokens.s6,
                            vertical: PlayerTokens.s2,
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 280),
                              child: PlayerSegmentedPill(
                                labels: [
                                  context.l10n.settingsPageLyricsTitle,
                                  context.l10n.playerPaneQueue,
                                ],
                                position: _landscapePosition,
                                onSelected: _selectLandscapeTab,
                                accent: accent,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                  maxWidth: WideLayout.maxContentWidth),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: PlayerTokens.s4,
                                ),
                                child: IndexedStack(
                                  index: _landscapeTab,
                                  children: [
                                    LyricsPane(
                                      song: song,
                                      accent: accent,
                                      paneVisible: _lyricsVisible,
                                    ),
                                    QueuePane(
                                      accent: accent,
                                      initialShowHistory:
                                          widget.queueShowsHistory,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  /// Desktop top bar: no touch drag handle or dismiss-drag, and no title (the
  /// cover column already carries it).
  Widget _buildWideHeader(BuildContext context, Song song, Color accent) {
    return PlayerRouteEntrance(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: PlayerTokens.s3,
          vertical: PlayerTokens.s1,
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              color: Colors.white,
              onPressed: PlayerPanel.close,
              tooltip: context.l10n.playerCloseEsc,
            ),
            const Spacer(),
            // The nav rail is behind this panel, so the timer needs its own way
            // in here — and this is where listening is actually happening.
            ListenableBuilder(
              listenable: SleepTimerService.instance,
              builder: (context, _) => IconButton(
                icon: AppIcon(
                  AppIcons.bedtime,
                  color: SleepTimerService.instance.isActive
                      ? accent
                      : Colors.white,
                ),
                tooltip: context.l10n.sleepTimerTitle,
                onPressed: () => context.pushApp(const SleepTimerScreen()),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.more_vert_rounded),
              color: Colors.white,
              tooltip: context.l10n.playerSongOptions,
              onPressed: () => showSongOptionsMenu(
                context,
                ref,
                song.filename,
                song.title,
                song: song,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, Song song) {
    return PlayerRouteEntrance(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onVerticalDragStart: _onDismissDragStart,
        onVerticalDragUpdate: _onDismissDragUpdate,
        onVerticalDragEnd: _onDismissDragEnd,
        onVerticalDragCancel: _onDismissDragCancel,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            PlayerTokens.s5,
            PlayerTokens.s2,
            PlayerTokens.s3,
            PlayerTokens.s1,
          ),
          child: Column(
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: PlayerTokens.s3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.28),
                  borderRadius: PlayerTokens.brPill,
                ),
              ),
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.keyboard_arrow_down_rounded),
                    color: Colors.white,
                    onPressed: PlayerPanel.close,
                    tooltip: context.l10n.actionClose,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: PlayerTokens.trackTitle(context),
                        ),
                        ClickableArtistText(
                          artist: song.artist,
                          textAlign: TextAlign.center,
                          style: PlayerTokens.trackSubtitle(context),
                          onArtistTap: (artistName) =>
                              songActionGoToArtistByName(
                            context,
                            ref,
                            artistName,
                            remote: song.isRemote,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.more_vert_rounded),
                    color: Colors.white,
                    tooltip: context.l10n.playerSongOptions,
                    onPressed: () => showSongOptionsMenu(
                      context,
                      ref,
                      song.filename,
                      song.title,
                      song: song,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pauses the tickers inside [child] while the pager moves it.
///
/// With [snapshot], the paused pane is also drawn from one texture for the
/// length of the swipe. Impeller keeps no raster cache, so otherwise every
/// frame replays the pane's edge-fade layer, word masks and glow blurs just to
/// slide content that cannot change while its tickers are off.
class _FrozenWhileMoving extends StatefulWidget {
  const _FrozenWhileMoving({
    required this.paused,
    required this.child,
    this.snapshot = false,
  });

  final ValueListenable<bool> paused;
  final Widget child;
  final bool snapshot;

  @override
  State<_FrozenWhileMoving> createState() => _FrozenWhileMovingState();
}

class _FrozenWhileMovingState extends State<_FrozenWhileMoving> {
  final SnapshotController _snapshot = SnapshotController();
  final _PixelSnappedSnapshotPainter _painter = _PixelSnappedSnapshotPainter();

  @override
  void initState() {
    super.initState();
    widget.paused.addListener(_syncSnapshot);
    _syncSnapshot();
  }

  @override
  void didUpdateWidget(_FrozenWhileMoving oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paused != widget.paused) {
      oldWidget.paused.removeListener(_syncSnapshot);
      widget.paused.addListener(_syncSnapshot);
    }
    _syncSnapshot();
  }

  @override
  void dispose() {
    widget.paused.removeListener(_syncSnapshot);
    _snapshot.dispose();
    _painter.dispose();
    super.dispose();
  }

  void _syncSnapshot() {
    _snapshot.allowSnapshotting = widget.snapshot && widget.paused.value;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.paused,
      child: widget.child,
      builder: (context, paused, child) => SnapshotWidget(
        controller: _snapshot,
        // A platform view cannot be captured; such a pane just draws live.
        mode: SnapshotMode.permissive,
        autoresize: true,
        painter: _painter,
        child: TickerMode(enabled: !paused, child: child!),
      ),
    );
  }
}

/// Draws the pane texture with nearest sampling. The texture is 1:1 with
/// device pixels, so this keeps text exactly as crisp as the live pane at
/// fractional swipe offsets, where bilinear sampling would soften it.
class _PixelSnappedSnapshotPainter extends SnapshotPainter {
  @override
  void paint(
    PaintingContext context,
    Offset offset,
    Size size,
    PaintingContextCallback painter,
  ) {
    painter(context, offset);
  }

  @override
  void paintSnapshot(
    PaintingContext context,
    Offset offset,
    Size size,
    ui.Image image,
    Size sourceSize,
    double pixelRatio,
  ) {
    context.canvas.drawImageRect(
      image,
      Offset.zero & sourceSize,
      offset & size,
      Paint()..filterQuality = FilterQuality.none,
    );
  }

  @override
  bool shouldRepaint(covariant _PixelSnappedSnapshotPainter oldPainter) =>
      false;
}

/// Cover-derived backdrop shared by all three panes. The accent scrim is driven
/// through [SmoothColorBuilder] so palette changes between tracks crossfade
/// instead of snapping.
class _PlayerBackdrop extends ConsumerWidget {
  final Song song;
  final Color accent;

  /// False when the OS has asked for less motion. The spin is decoration; it is
  /// the first thing to go.
  final bool allowSpin;

  const _PlayerBackdrop({
    required this.song,
    required this.accent,
    required this.allowSpin,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SmoothColorBuilder(
      targetColor: accent,
      builder: (context, color) {
        final gradientColors = [
          Color.alphaBlend(
            color.withValues(alpha: 0.18),
            Colors.black.withValues(alpha: 0.68),
          ),
          Colors.black.withValues(alpha: 0.94),
        ];
        // The spin follows playback rather than running forever. Rotating and
        // scaling a full-screen image repaints the whole backdrop every frame,
        // and a paused player left it doing that indefinitely with nothing to
        // be in time with.
        return ValueListenableBuilder<bool>(
          valueListenable:
              ref.watch(audioPlayerManagerProvider).playingNotifier,
          builder: (context, playing, _) {
            return Stack(
              fit: StackFit.expand,
              children: [
                BlurredBackground(
                  url: song.coverUrl ?? '',
                  filename: song.filename,
                  slowSpin: playing && allowSpin,
                  gradientColors: gradientColors,
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Pinned transport: seek bar plus controls. Lives in the shell so it stays
/// put — and keeps working — no matter which pane is showing.
class _TransportDock extends ConsumerWidget {
  final Song song;
  final Color accent;

  const _TransportDock({required this.song, required this.accent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final player = audioManager.player;

    // Deliberately sits directly on the backdrop — no card, no border. Nesting
    // the controls inside another surface just stacks boxes on boxes. Narrow
    // windows pull the gutters and the bottom slack in so the seek bar and
    // controls keep their share of a short portrait window.
    final compact = WideLayout.isCompact(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? PlayerTokens.s3 : PlayerTokens.s5,
        PlayerTokens.s2,
        compact ? PlayerTokens.s3 : PlayerTokens.s5,
        compact ? PlayerTokens.s4 : PlayerTokens.s6,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The seek bar follows the playhead several times a second, and it
          // sits in the same layer as the backdrop, the glow and the mote
          // field. Its own boundary keeps those out of its repaints.
          RepaintBoundary(
            child: StreamBuilder<Duration?>(
              stream: player.durationStream,
              initialData: player.duration,
              builder: (context, snapshot) {
                final total = snapshot.data ?? song.duration ?? Duration.zero;
                return TrackProgressBar(
                  song: song,
                  total: total,
                  player: player,
                );
              },
            ),
          ),
          const SizedBox(height: PlayerTokens.s1),
          _buildControls(context, ref, audioManager, player),
        ],
      ),
    );
  }

  Widget _buildControls(
    BuildContext context,
    WidgetRef ref,
    AudioPlayerManager audioManager,
    AudioPlayer player,
  ) {
    // Both streams matter: the sequence drives hasPrevious/hasNext, and loop mode
    // feeds into them too (repeat-all wraps around, so the ends stay enabled).
    return StreamBuilder<LoopMode>(
      stream: player.loopModeStream,
      initialData: player.loopMode,
      builder: (context, loopSnapshot) {
        return StreamBuilder<SequenceState?>(
          stream: player.sequenceStateStream,
          builder: (context, _) => _buildControlRow(
            context,
            audioManager,
            player,
            loopSnapshot.data ?? LoopMode.off,
          ),
        );
      },
    );
  }

  Widget _buildControlRow(
    BuildContext context,
    AudioPlayerManager audioManager,
    AudioPlayer player,
    LoopMode loopMode,
  ) {
    final canSkipPrevious = player.hasPrevious;
    final canSkipNext = player.hasNext;
    final disabled = Colors.white.withValues(alpha: PlayerTokens.aTertiary);
    final compact = WideLayout.isCompact(context);
    final skipSize =
        compact ? PlayerTokens.skipIconSizeCompact : PlayerTokens.skipIconSize;
    final playSize = compact
        ? PlayerTokens.playControlSizeCompact
        : PlayerTokens.playControlSize;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        RepeatToggleButton(
          loopMode: loopMode,
          accent: accent,
          idleColor: disabled,
          onChanged: player.setLoopMode,
        ),
        SkipButton(
          icon: Icons.skip_previous_rounded,
          size: skipSize,
          color: canSkipPrevious ? Colors.white : disabled,
          direction: -1,
          onTap: canSkipPrevious ? player.seekToPrevious : null,
        ),
        PlayPauseDisc(
          audioManager: audioManager,
          accent: accent,
          size: playSize,
        ),
        NextFastForwardButton(
          audioManager: audioManager,
          canSkipNext: canSkipNext,
          size: skipSize,
          color: Colors.white,
          disabledColor: disabled,
          accent: accent,
        ),
        HopIconButton(
          icon: Icons.ios_share_rounded,
          color: disabled,
          tooltip: context.l10n.songMenuShare,
          onPressed: () => songActionShare(context, song),
        ),
      ],
    );
  }
}
