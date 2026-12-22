import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../services/display_refresh_service.dart';
import '../../services/sleep_timer_service.dart';
import '../../l10n/l10n.dart';
import '../components/app_icon.dart';
import '../components/player_segmented_pill.dart';
import '../components/song_actions.dart';
import '../cover_gradient/full_bleed_player_screen.dart';
import '../player_panel/player_panel.dart';
import '../routes/app_page_route.dart';
import '../tokens/app_icons.dart';
import '../tokens/player_tokens.dart';
import '../utils/wide_layout.dart';
import '../motion/frozen_pane.dart';
import '../widgets/beat_cover_glow.dart';
import '../widgets/beat_particle_field.dart';
import '../widgets/blurred_background.dart';
import '../widgets/clickable_artist_text.dart';
import '../widgets/smooth_color_builder.dart';
import '../widgets/song_options_menu.dart';
import 'player/lyrics_pane.dart';
import 'player/now_playing_pane.dart';
import 'player/player_shell_state.dart';
import 'player/transport_dock.dart';
import 'player/queue_pane.dart';
import 'sleep_timer_screen.dart';

export 'player/player_shell_state.dart' show PlayerPane;

/// The unified player: Lyrics ◀ Player ▶ Queue.
///
/// This shell owns *all* the chrome — the cover backdrop, the header, the
/// segmented pill and the transport dock. The three panes render content only.
/// That split is deliberate: the panes cannot drift apart stylistically because
/// they no longer own the pieces that would let them.
class UnifiedPlayerScreen extends ConsumerWidget {
  final PlayerPane initialPane;

  /// Opens the Queue pane directly on its History segment.
  final bool queueShowsHistory;

  const UnifiedPlayerScreen({
    super.key,
    this.initialPane = PlayerPane.player,
    this.queueShowsHistory = false,
  });

  /// Each design owns its whole lifecycle, so only one motion controller and
  /// one set of listeners ever runs.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool useFullBleed = ref.watch(
      settingsProvider.select((s) => s.fullBleedDesignEnabled),
    );
    return useFullBleed
        ? FullBleedPlayerScreen(
            initialPane: initialPane,
            queueShowsHistory: queueShowsHistory,
          )
        : _ClassicPlayerScreen(
            initialPane: initialPane,
            queueShowsHistory: queueShowsHistory,
          );
  }
}

class _ClassicPlayerScreen extends PlayerShell {
  const _ClassicPlayerScreen({
    required super.initialPane,
    required super.queueShowsHistory,
  });

  @override
  ConsumerState<_ClassicPlayerScreen> createState() =>
      _ClassicPlayerScreenState();
}

class _ClassicPlayerScreenState extends PlayerShellState<_ClassicPlayerScreen> {
  /// Let the glow layer locate the artwork inside the pane, and convert it into
  /// the shell's coordinates. The glow is painted up here so it can spill past
  /// the pane, which clips.
  final GlobalKey _shellKey = GlobalKey(debugLabel: 'player shell');

  @override
  String get wakeLockReason => 'unified_player_lyrics';

  @override
  Color get backgroundColor => Colors.transparent;

  Widget _buildDock(Song song, Color accent) {
    // Narrow windows pull the gutters and the bottom slack in so the seek bar
    // and controls keep their share of a short portrait window.
    final compact = WideLayout.isCompact(context);
    final gutter = compact ? PlayerTokens.s3 : PlayerTokens.s5;
    return PlayerTransportDock(
      song: song,
      accent: accent,
      idleColor: Colors.white.withValues(alpha: PlayerTokens.aTertiary),
      padding: EdgeInsets.fromLTRB(
        gutter,
        PlayerTokens.s2,
        gutter,
        compact ? PlayerTokens.s4 : PlayerTokens.s6,
      ),
    );
  }

  @override
  Widget buildBody(BuildContext context, Song song, Color accent) {
    final swipePanes =
        ref.watch(settingsProvider.select((s) => s.playerSwipeChangesPane));
    final showParticles = !reduceMotion &&
        ref.watch(
            settingsProvider.select((s) => s.beatReactiveParticlesEnabled));
    final showGlow = !reduceMotion &&
        ref.watch(settingsProvider.select((s) => s.beatReactiveCoverEnabled));
    final isWide = WideLayout.isWide(context);
    syncLayout(isWide: isWide);

    return Stack(
      key: _shellKey,
      children: [
        // Backdrop — built outside the PageView so swiping never re-blurs it.
        Positioned.fill(
          child: _PlayerBackdrop(
            song: song,
            accent: accent,
            allowSpin: !reduceMotion,
          ),
        ),
        // Above the backdrop but below the content column, so the glow bleeds
        // across the whole screen while the pill, title and dock stay crisp on
        // top of it.
        if (showGlow)
          Positioned.fill(
            child: ValueListenableBuilder<bool>(
              valueListenable: nowPlayingVisible,
              child: BeatCoverGlow(
                controller: motion,
                coverKey: coverKey,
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
            child: BeatParticleField(controller: motion, accent: accent),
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
                      onVerticalDragStart: onDismissDragStart,
                      onVerticalDragUpdate: onDismissDragUpdate,
                      onVerticalDragEnd: onDismissDragEnd,
                      onVerticalDragCancel: onDismissDragCancel,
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
                          position: pagePosition,
                          onSelected: goToPane,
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
                          onNotification: onPagerNotification,
                          child: PageView(
                            controller: pageController,
                            allowImplicitScrolling: neighboursWarm,
                            // Tracks mode hands horizontal swipes to the cover's
                            // track switcher and navigates panes by the pill only.
                            physics: swipePanes
                                ? const ClampingScrollPhysics()
                                : const NeverScrollableScrollPhysics(),
                            children: [
                              FrozenPane(
                                moving: paneMoving,
                                visible: lyricsVisible,
                                snapshot: true,
                                child: LyricsPane(
                                  song: song,
                                  accent: accent,
                                  paneVisible: lyricsVisible,
                                ),
                              ),
                              FrozenPane(
                                moving: paneMoving,
                                // Not gated on visibility: a track change on
                                // another pane must finish its cover animation.
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  dragStartBehavior: DragStartBehavior.down,
                                  onVerticalDragStart: onDismissDragStart,
                                  onVerticalDragUpdate: onDismissDragUpdate,
                                  onVerticalDragEnd: onDismissDragEnd,
                                  onVerticalDragCancel: onDismissDragCancel,
                                  child: NowPlayingPane(
                                    song: song,
                                    accent: accent,
                                    motion: motion,
                                    coverKey: coverKey,
                                    paneVisible: nowPlayingVisible,
                                  ),
                                ),
                              ),
                              FrozenPane(
                                moving: paneMoving,
                                visible: queueVisible,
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
                    _buildDock(song, accent),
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
                            motion: motion,
                            coverKey: coverKey,
                            paneVisible: nowPlayingVisible,
                          ),
                        ),
                        _buildDock(song, accent),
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
                                position: landscapePosition,
                                onSelected: selectLandscapeTab,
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
                                  index: landscapeTab,
                                  children: [
                                    FrozenPane(
                                      moving: paneMoving,
                                      visible: lyricsVisible,
                                      child: LyricsPane(
                                        song: song,
                                        accent: accent,
                                        paneVisible: lyricsVisible,
                                      ),
                                    ),
                                    FrozenPane(
                                      moving: paneMoving,
                                      visible: queueVisible,
                                      child: QueuePane(
                                        accent: accent,
                                        initialShowHistory:
                                            widget.queueShowsHistory,
                                      ),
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
        onVerticalDragStart: onDismissDragStart,
        onVerticalDragUpdate: onDismissDragUpdate,
        onVerticalDragEnd: onDismissDragEnd,
        onVerticalDragCancel: onDismissDragCancel,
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
