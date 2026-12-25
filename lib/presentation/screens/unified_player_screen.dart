import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/settings_provider.dart';
import '../../services/sleep_timer_service.dart';
import '../../l10n/l10n.dart';
import '../components/app_icon.dart';
import '../components/player_segmented_pill.dart';
import '../player_panel/player_panel.dart';
import '../routes/app_page_route.dart';
import '../tokens/app_icons.dart';
import '../tokens/player_tokens.dart';
import '../utils/wide_layout.dart';
import '../motion/frozen_pane.dart';
import '../widgets/beat_particle_field.dart';
import '../widgets/song_options_menu.dart';
import 'player/lyrics_pane.dart';
import 'player/now_playing_pane.dart';
import 'player/player_stage.dart';
import 'player/player_shell_state.dart';
import 'player/transport_dock.dart';
import 'player/queue_pane.dart';
import 'sleep_timer_screen.dart';
import '../tokens/app_tokens.dart';
import '../widgets/ambient_background.dart';

export 'player/player_shell_state.dart' show PlayerPane;

/// The unified player: Lyrics ◀ Player ▶ Queue.
///
/// The panes render content only. [PlayerStage] frames them on phones, this
/// screen on wide windows.
class UnifiedPlayerScreen extends PlayerShell {
  const UnifiedPlayerScreen({
    super.key,
    super.initialPane = PlayerPane.player,

    /// Opens the Queue pane directly on its History segment.
    super.queueShowsHistory = false,
  });

  @override
  ConsumerState<UnifiedPlayerScreen> createState() =>
      _UnifiedPlayerScreenState();
}

class _UnifiedPlayerScreenState extends PlayerShellState<UnifiedPlayerScreen> {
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
      idleColor: AppTokens.fgPrimary.withValues(alpha: PlayerTokens.aSecondary),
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
    final showParticles = !reduceMotion &&
        ref.watch(
            settingsProvider.select((s) => s.beatReactiveParticlesEnabled));
    final isWide = WideLayout.isWide(context);
    syncLayout(isWide: isWide);

    return Stack(
      children: [
        const Positioned.fill(child: AmbientLayer()),
        // Chrome, so the field carries across all three panes rather than
        // living inside one of them.
        if (showParticles)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: BeatParticleField(
                  controller: motion,
                  accent: accent,
                  opacity: 0.55,
                ),
              ),
            ),
          ),
        if (isWide)
          SafeArea(child: _buildWideContent(context, song, accent))
        else
          PlayerStage(shell: this, song: song, accent: accent),
      ],
    );
  }

  /// Wide-window arrangement: cover and transport pinned left, Lyrics/Queue
  /// tabbed on the right. Reuses the same panes as portrait, so playback,
  /// and motion wiring stay untouched. The cover column shrinks below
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
              icon: const AppIcon(AppIcons.arrowDown),
              color: AppTokens.fgPrimary,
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
                      : AppTokens.fgPrimary,
                ),
                tooltip: context.l10n.sleepTimerTitle,
                onPressed: () => context.pushApp(const SleepTimerScreen()),
              ),
            ),
            IconButton(
              icon: const AppIcon(AppIcons.more),
              color: AppTokens.fgPrimary,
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
}
