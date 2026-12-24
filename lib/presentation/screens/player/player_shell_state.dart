import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/services/panel_release.dart';
import '../../../l10n/l10n.dart';
import '../../../models/song.dart';
import '../../../providers/providers.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/theme_provider.dart';
import '../../../services/audio_player_manager.dart';
import '../../../services/display_refresh_service.dart';
import '../../../services/power_state_service.dart';
import '../../../services/screen_wake_lock_service.dart';
import '../../../theme/app_theme.dart';
import '../../motion/motion.dart';
import '../../player_panel/player_morph.dart';
import '../../player_panel/player_panel.dart';
import '../../tokens/player_tokens.dart';
import '../../widgets/player_motion.dart';

enum PlayerPane { lyrics, player, queue }

abstract class PlayerShell extends ConsumerStatefulWidget {
  final PlayerPane initialPane;
  final bool queueShowsHistory;

  const PlayerShell({
    super.key,
    required this.initialPane,
    required this.queueShowsHistory,
  });
}

/// Everything the player designs share: which pane is open and visible, the motion
/// controller and its beat maps, refresh rate, wake lock and panel drags.
/// A design only lays the panes out, in [buildBody].
abstract class PlayerShellState<T extends PlayerShell> extends ConsumerState<T>
    with
        TickerProviderStateMixin,
        WidgetsBindingObserver,
        RouteSettledMixin<T> {
  /// Distinct per design: both can be mounted for a moment when switching.
  @protected
  String get wakeLockReason;

  @protected
  Color get backgroundColor;

  @protected
  Widget buildBody(BuildContext context, Song song, Color accent);

  /// Drives every beat-reactive element on this screen. Owned by the shell so
  /// the cover and the particle field share one ticker and one playhead clock
  /// rather than each running their own.
  late final PlayerMotionController motion;

  /// How far the phone player is into its lyrics and its queue, 0 to 1. Both
  /// run on springs and may pass their ends slightly. The queue lies over
  /// whichever of the cover and the lyrics was open.
  late final AnimationController lyricsOpen =
      AnimationController.unbounded(vsync: this);
  late final AnimationController queueOpen =
      AnimationController.unbounded(vsync: this);

  /// What a phone is showing, or on its way to.
  late final ValueNotifier<PlayerPane> openPane =
      ValueNotifier(widget.initialPane);

  /// Position of the Lyrics/Queue switch on wide windows. The wide layout has
  /// no PageView to drive it, so this is set directly on tap.
  final ValueNotifier<double> landscapePosition = ValueNotifier(0);

  /// Whether the Now Playing pane is the one being looked at. The panes are kept
  /// alive across swipes, which is right for state but wrong for a video
  /// decoder — it would keep running behind the Lyrics or Queue pane.
  final ValueNotifier<bool> nowPlayingVisible = ValueNotifier(false);
  final ValueNotifier<bool> lyricsVisible = ValueNotifier(false);
  final ValueNotifier<bool> queueVisible = ValueNotifier(false);

  /// Whether the cover view's lyric line can be seen.
  final ValueNotifier<bool> lyricLineVisible = ValueNotifier(false);

  /// True while the phone player moves between panes: the panes and the
  /// decorative layers are paused so the move carries cached rasters.
  final ValueNotifier<bool> paneMoving = ValueNotifier(false);

  /// Finger travel that opens the lyrics and the queue, set by the layout.
  Size paneTravel = const Size(1, 1);
  bool _paneDragging = false;
  double _paneDragFrom = 0;

  /// Where the finger has the pane; the pane itself gives way past its ends.
  double _paneDragAt = 0;
  static const double _paneDragRoom = 0.16;

  // Shared with the panel, which flies the artwork in from the dock's bar.
  final GlobalKey coverKey = PlayerCoverAnchor.panelKey;

  bool _wakeLockHeld = false;
  bool _appActive = true;

  /// Someone can actually see the player. It stays mounted behind a closed
  /// panel, where everything below has to stand still.
  bool get _active => _appActive && PlayerPanel.onScreen.value;

  /// Whether the neighbouring panes are built ahead of the first swipe, which
  /// otherwise builds a whole list on the frames that should be moving it.
  bool neighboursWarm = false;
  Timer? _warmTimer;
  static const Duration _warmDelay = Duration(milliseconds: 150);

  /// Right-column tab on wide windows: 0 is Lyrics, 1 is Queue. Seeded from
  /// the opening pane so a deep link into Queue lands on Queue.
  late int landscapeTab;

  /// Last layout passed to [syncLayout]. Lets [_syncWakeLock] know
  /// whether the lyrics selection lives in [openPane] or the wide tab.
  bool showingWide = false;

  /// Mirrors the OS "remove animations" accessibility switch. When it is on,
  /// every self-driven animation on this screen stops — the beat motion, the
  /// mote field and the backdrop spin — regardless of what the appearance
  /// settings say. The user has already told the system what they want.
  bool reduceMotion = false;

  /// Guards against a slow analysis landing after the user has skipped on.
  String? _beatMapFilename;
  int _beatMapToken = 0;
  StreamSubscription<String>? _beatMapSub;
  late final AudioPlayerManager manager;

  @override
  void initState() {
    super.initState();
    _resetPanes();
    landscapeTab = switch (widget.initialPane) {
      PlayerPane.queue => 1,
      _ => 0,
    };
    landscapePosition.value = landscapeTab.toDouble();
    _syncPaneVisibility();
    PlayerPanel.onScreen.addListener(_syncActive);
    PlayerPanel.coversScreen.addListener(_warmNeighbours);

    WidgetsBinding.instance.addObserver(this);

    manager = ref.read(audioPlayerManagerProvider);
    motion = PlayerMotionController(player: manager.player)
      ..attach(this)
      ..appActive = _active;
    manager.currentSongNotifier.addListener(_onSongChanged);
    manager.playingNotifier.addListener(_syncWakeLock);
    manager.playingNotifier.addListener(_syncRefresh);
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
      _warmNeighbours();
    });
  }

  @override
  void dispose() {
    DisplayRefreshService.instance.leavePlayer();
    PlayerPanel.onScreen.removeListener(_syncActive);
    PlayerPanel.coversScreen.removeListener(_warmNeighbours);
    _warmTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _beatMapSub?.cancel();
    manager.currentSongNotifier.removeListener(_onSongChanged);
    manager.playingNotifier.removeListener(_syncWakeLock);
    manager.playingNotifier.removeListener(_syncRefresh);
    PowerStateService.instance.powerSave.removeListener(_syncMotionSettings);
    PowerStateService.instance.powerSave.removeListener(_syncRefresh);
    lyricsOpen.dispose();
    queueOpen.dispose();
    openPane.dispose();
    motion.dispose();
    landscapePosition.dispose();
    nowPlayingVisible.dispose();
    lyricsVisible.dispose();
    queueVisible.dispose();
    lyricLineVisible.dispose();
    paneMoving.dispose();
    _releaseWakeLock();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MotionPolicy.of(context).reduceMotion;
    if (reduce == reduceMotion) return;
    reduceMotion = reduce;
    // Deferred: this runs inside the build phase, and the motion setters notify
    // the painters listening to them.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncMotionSettings();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    _appActive = state == AppLifecycleState.resumed;
    _syncActive();
  }

  /// Stops every visual and lyric listener while nobody can see the player.
  void _syncActive() {
    if (!mounted) return;
    final active = _active;
    motion.appActive = active;
    if (active) {
      _syncPaneVisibility();
      _syncRefresh();
      _syncWakeLock();
      if (motion.beatMap == null) _onSongChanged();
    } else {
      // A swipe cut short by the app going away never reports its end.
      _paneDragging = false;
      _finishPanes();
      // The next opening starts where the player was asked to open.
      if (!PlayerPanel.onScreen.value) _resetPanes();
      _syncPaneVisibility();
      DisplayRefreshService.instance.leavePlayer();
      _releaseWakeLock();
    }
  }

  void _warmNeighbours() {
    if (neighboursWarm || !PlayerPanel.coversScreen.value) return;
    _warmTimer?.cancel();
    _warmTimer = Timer(_warmDelay, () {
      if (!mounted || neighboursWarm || !PlayerPanel.coversScreen.value) {
        return;
      }
      setState(() => neighboursWarm = true);
    });
  }

  /// Single place that maps layout state onto the visibility notifiers, so the
  /// phone and the wide side-by-side layouts cannot disagree about
  /// whether video may decode or lyrics may sync.
  void _syncPaneVisibility() {
    if (!_active) {
      nowPlayingVisible.value = false;
      lyricsVisible.value = false;
      queueVisible.value = false;
      lyricLineVisible.value = false;
      return;
    }
    if (showingWide) {
      nowPlayingVisible.value = true;
      lyricsVisible.value = landscapeTab == 0;
      queueVisible.value = landscapeTab == 1;
      return;
    }
    final bool lyrics = _towardsLyrics;
    final bool queue = openPane.value == PlayerPane.queue;
    // The artwork never leaves the page, so neither does its video.
    nowPlayingVisible.value = true;
    // A pane counts as visible for the whole of a move, so it has caught up by
    // the time it is drawn.
    lyricsVisible.value =
        (lyrics && !queue) || (paneMoving.value && lyricsOpen.value != 0);
    queueVisible.value = queue || queueOpen.value != 0;
    lyricLineVisible.value = (!lyrics && !queue) || paneMoving.value;
  }

  /// Loads the beat map for whatever is now playing.
  ///
  /// Reads the cache first so an already-analysed track locks on instantly;
  /// only falls through to analysis when there is nothing cached, during which
  /// the motion layer breathes rather than sitting still.
  Future<void> _onSongChanged() async {
    if (!mounted) return;
    final song = manager.currentSongNotifier.value;
    if (song == null) {
      _beatMapFilename = null;
      motion.beatMap = null;
      return;
    }
    unawaited(
      ref.read(userDataProvider.notifier).enrichRemoteSongMetadata(song),
    );
    if (song.filename == _beatMapFilename && motion.beatMap != null) return;
    if (!_active) {
      // Analysing decodes the whole file. Out of sight that is wasted battery;
      // becoming visible asks again.
      _beatMapToken++;
      _beatMapFilename = null;
      motion.beatMap = null;
      return;
    }

    _beatMapFilename = song.filename;
    final token = ++_beatMapToken;
    motion.beatMap = null;

    if (!mounted) return;
    final service = ref.read(beatAnalysisServiceProvider);
    final cached = await service.readCached(song.filename);
    if (!mounted || token != _beatMapToken) return;
    if (cached != null) {
      motion.beatMap = cached;
      return;
    }

    // Analysis is heavy: let the sheet finish opening first, or the decode
    // competes with the transition for the frame budget.
    await whenRouteSettled();
    if (!mounted || token != _beatMapToken) return;

    final analyzed = await service.analyzeSong(song);
    if (!mounted || token != _beatMapToken) return;
    motion.beatMap = analyzed;
  }

  /// Picks up a map that finished analysing for the track already playing.
  void _onBeatMapReady(String filename) {
    if (!mounted || filename != _beatMapFilename) return;
    unawaited(_onSongChanged());
  }

  void _syncMotionSettings() {
    if (!mounted) return;
    final settings = ref.read(settingsProvider);
    motion
      ..powerSave = PowerStateService.instance.powerSave.value
      ..enabled = !reduceMotion &&
          (settings.beatReactiveCoverEnabled ||
              settings.beatReactiveParticlesEnabled)
      ..coverIntensity = settings.coverMotionIntensity
      ..particleIntensity = settings.particleMotionIntensity
      ..coverCustomIntensity = settings.coverMotionCustomIntensity
      ..particleCustomIntensity = settings.particleMotionCustomIntensity
      ..latencyMs = settings.playerMotionLatencyMs;
  }

  void _setPaneMoving(bool moving) {
    if (paneMoving.value == moving) return;
    paneMoving.value = moving;
    motion.visualHold = moving;
  }

  void _syncRefresh() {
    if (!mounted || !_active) return;
    DisplayRefreshService.instance.enterPlayer(
      powerSave: PowerStateService.instance.powerSave.value,
    );
  }

  /// Holds the screen awake only while the Lyrics pane is showing, the
  /// setting is on, and playback is active. The service is reason-counted, so
  /// acquire/release must stay balanced — [_wakeLockHeld] is what guarantees
  /// that.
  void _syncWakeLock() {
    if (!mounted || !_active) return;
    final playing = manager.playingNotifier.value;
    final lyricsSelected =
        showingWide ? landscapeTab == 0 : openPane.value == PlayerPane.lyrics;
    final wanted = lyricsSelected &&
        ref.read(settingsProvider).keepScreenAwakeOnLyrics &&
        playing;

    if (wanted && !_wakeLockHeld) {
      _wakeLockHeld = true;
      ScreenWakeLockService.instance.acquire(wakeLockReason);
    } else if (!wanted && _wakeLockHeld) {
      _releaseWakeLock();
    }
  }

  void _releaseWakeLock() {
    if (!_wakeLockHeld) return;
    _wakeLockHeld = false;
    ScreenWakeLockService.instance.release(wakeLockReason);
  }

  /// Where the lyrics are heading, also while the queue lies over them.
  bool _towardsLyrics = false;

  void _resetPanes() {
    _towardsLyrics = widget.initialPane == PlayerPane.lyrics;
    lyricsOpen.value = _towardsLyrics ? 1 : 0;
    queueOpen.value = widget.initialPane == PlayerPane.queue ? 1 : 0;
    openPane.value = widget.initialPane;
  }

  /// Every move below starts from wherever the page is and at the speed it has,
  /// so a tap or a finger can turn a move around halfway.
  void goToPane(PlayerPane pane) {
    if (pane != PlayerPane.queue) _towardsLyrics = pane == PlayerPane.lyrics;
    _movePanes(queue: pane == PlayerPane.queue);
  }

  /// Back to whatever the queue was opened over.
  void closeQueue() => _movePanes(queue: false);

  void _movePanes({
    required bool queue,
    double? lyricsVelocity,
    double? queueVelocity,
  }) {
    // Let go past an end, a pane only has its way back to make.
    double? homeward(AnimationController pane, double? velocity) =>
        velocity != null &&
                ((pane.value < 0 && velocity < 0) ||
                    (pane.value > 1 && velocity > 0))
            ? 0
            : velocity;
    openPane.value = queue
        ? PlayerPane.queue
        : _towardsLyrics
            ? PlayerPane.lyrics
            : PlayerPane.player;
    _syncWakeLock();
    DisplayRefreshService.instance.boost120();
    if (MotionPolicy.read(context).reduceMotion) {
      _finishPanes();
      return;
    }
    _startPanes();
    _drivePane(lyricsOpen, _towardsLyrics ? 1 : 0,
        homeward(lyricsOpen, lyricsVelocity));
    _drivePane(queueOpen, queue ? 1 : 0, homeward(queueOpen, queueVelocity));
  }

  void _drivePane(
    AnimationController pane,
    double target,
    double? velocity,
  ) {
    MotionSprings.driveTo(
      pane,
      target,
      spring: MotionSprings.stage,
      velocity: velocity,
      onDone: _finishPanesWhenStill,
    );
  }

  void _startPanes() {
    if (paneMoving.value) {
      _syncPaneVisibility();
      return;
    }
    _setPaneMoving(true);
    // The list first, so the picture taken of it is of a list on its feet.
    _syncPaneVisibility();
  }

  void _finishPanesWhenStill() {
    if (!mounted || _paneDragging) return;
    if (lyricsOpen.isAnimating || queueOpen.isAnimating) return;
    _finishPanes();
  }

  void _finishPanes() {
    // A spring stops within a hair of its seat.
    lyricsOpen.value = _towardsLyrics ? 1 : 0;
    queueOpen.value = openPane.value == PlayerPane.queue ? 1 : 0;
    _setPaneMoving(false);
    _syncPaneVisibility();
  }

  void _onPaneDragStart(AnimationController pane) {
    pane.stop();
    _paneDragging = true;
    _paneDragFrom = pane.value;
    _paneDragAt = PanelRelease.unresist(
      pane.value,
      low: 0,
      high: 1,
      room: _paneDragRoom,
    );
    _startPanes();
    _syncPaneVisibility();
  }

  void _onPaneDragUpdate(AnimationController pane, double delta) {
    DisplayRefreshService.instance.boost120();
    _paneDragAt += delta;
    pane.value = PanelRelease.resist(
      _paneDragAt,
      low: 0,
      high: 1,
      room: _paneDragRoom,
    );
    _syncPaneVisibility();
  }

  /// Whether a released pane should end up open.
  bool _landsOpen(AnimationController pane, double velocity) {
    _paneDragging = false;
    if (velocity.abs() > 0.6) return velocity > 0;
    final double moved = pane.value - _paneDragFrom;
    return moved.abs() > 0.2 ? moved > 0 : _paneDragFrom > 0.5;
  }

  void onQueueDragStart() => _onPaneDragStart(queueOpen);

  void onQueueDragUpdate(DragUpdateDetails details) => _onPaneDragUpdate(
        queueOpen,
        -(details.primaryDelta ?? 0) / paneTravel.height,
      );

  void onQueueDragEnd([double pixelsPerSecond = 0]) {
    final double velocity = -pixelsPerSecond / paneTravel.height;
    _movePanes(
      queue: _landsOpen(queueOpen, velocity),
      queueVelocity: velocity,
    );
  }

  void onLyricsDragStart() => _onPaneDragStart(lyricsOpen);

  void onLyricsDragUpdate(DragUpdateDetails details) => _onPaneDragUpdate(
        lyricsOpen,
        (details.primaryDelta ?? 0) / paneTravel.width,
      );

  void onLyricsDragEnd([double pixelsPerSecond = 0]) {
    final double velocity = pixelsPerSecond / paneTravel.width;
    _towardsLyrics = _landsOpen(lyricsOpen, velocity);
    _movePanes(queue: false, lyricsVelocity: velocity);
  }

  void selectLandscapeTab(int index) {
    if (index == landscapeTab) return;
    setState(() => landscapeTab = index);
    landscapePosition.value = index.toDouble();
    _syncPaneVisibility();
    _syncWakeLock();
  }

  // The panel owns the motion; this screen only reports the finger. Drags start
  // from the touch point, so the surface follows the first pixel instead of
  // waiting for the touch slop to be crossed.
  PlayerPanelController? get _panel => PlayerPanel.controller;

  void onDismissDragStart(DragStartDetails details) =>
      _panel?.dragStart(details);

  void onDismissDragUpdate(DragUpdateDetails details) =>
      _panel?.dragUpdate(details);

  void onDismissDragEnd(DragEndDetails details) =>
      _panel?.dragEnd(velocity: details.primaryVelocity ?? 0);

  void onDismissDragCancel() => _panel?.dragCancel();

  /// Pulls the whole player down when dragged.
  Widget dismissDrag({
    required Widget child,
    HitTestBehavior behavior = HitTestBehavior.translucent,
  }) =>
      GestureDetector(
        behavior: behavior,
        dragStartBehavior: DragStartBehavior.down,
        onVerticalDragStart: onDismissDragStart,
        onVerticalDragUpdate: onDismissDragUpdate,
        onVerticalDragEnd: onDismissDragEnd,
        onVerticalDragCancel: onDismissDragCancel,
        child: child,
      );

  @override
  Widget build(BuildContext context) {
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
                backgroundColor: backgroundColor,
                body: ValueListenableBuilder<Song?>(
                  valueListenable:
                      ref.watch(audioPlayerManagerProvider).currentSongNotifier,
                  builder: (context, song, _) {
                    if (song == null) return _buildEmptyState(context);
                    return buildBody(context, song, accent);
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

  /// Records which layout is on screen; call from [buildBody].
  @protected
  void syncLayout({required bool isWide}) {
    if (isWide == showingWide) return;
    showingWide = isWide;
    // Deferred: notifiers fan out to painters and lyric listeners.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncPaneVisibility();
      _syncWakeLock();
    });
  }
}
