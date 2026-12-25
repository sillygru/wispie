import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../models/song.dart';
import '../../../providers/providers.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/display_refresh_service.dart';
import '../../components/favorite_heart_button.dart';
import '../../components/player_segmented_pill.dart';
import '../../components/player_page_header.dart';
import '../../components/pressable.dart';
import '../../components/song_actions.dart';
import '../../motion/frozen_pane.dart';
import '../../motion/motion.dart';
import '../../player_panel/player_morph.dart';
import '../../player_panel/player_panel.dart';
import '../../tokens/player_tokens.dart';
import '../../widgets/clickable_artist_text.dart';
import '../../widgets/now_playing_lyric_peek.dart';
import '../../widgets/shrink_then_wrap_text.dart';
import 'cover_stage.dart';
import 'lyrics_pane.dart';
import 'player_shell_state.dart';
import 'player_stage_layout.dart';
import 'queue_page.dart';
import 'transport_dock.dart';
import 'video_surface.dart';
import '../../tokens/app_tokens.dart';
import '../../components/app_icon.dart';
import '../../tokens/app_icons.dart';

/// The phone player: cover, lyrics and queue as one page whose pieces travel.
/// The artwork, title and controls exist once and move to where the open pane
/// wants them; nothing slides over anything else. [PlayerStageDelegate] says
/// where each piece goes, [PlayerShellState] runs the movement.
///
/// Both player designs use it and only bring their own backdrop. It fills the
/// window and keeps clear of the system bars itself.
class PlayerStage extends ConsumerStatefulWidget {
  final PlayerShellState shell;
  final Song song;
  final Color accent;

  const PlayerStage({
    super.key,
    required this.shell,
    required this.song,
    required this.accent,
  });

  @override
  ConsumerState<PlayerStage> createState() => _PlayerStageState();
}

class _PlayerStageState extends ConsumerState<PlayerStage>
    with SingleTickerProviderStateMixin {
  late final ValueNotifier<int> _queueTab =
      ValueNotifier(_shell.widget.queueShowsHistory ? 1 : 0);

  /// How much of the lyric line's row is open. Songs without timed lyrics have
  /// no line, and the title moves down into the gap.
  late final AnimationController _lineRoom =
      AnimationController.unbounded(vsync: this, value: 1);
  bool _lineKnown = false;

  late final Listenable _moves =
      Listenable.merge([_shell.lyricsOpen, _shell.queueOpen, _open]);
  late final Listenable _repaint = Listenable.merge([_moves, _lineRoom]);

  /// 0 as the dock's bar, 1 as the page.
  final Animation<double> _open =
      PlayerPanel.controller?.progress ?? kAlwaysCompleteAnimation;

  /// Null until a vertical drag shows whether it pulls the queue or the player.
  bool? _dragsQueue;
  DragStartDetails? _dragStart;
  bool _dragsLyrics = false;

  /// Built ahead of the first visit once the player has settled, and kept.
  bool _lyricsBuilt = false;
  bool _queueBuilt = false;

  PlayerShellState get _shell => widget.shell;

  @override
  void initState() {
    super.initState();
    PlayerPanel.backHandler = _onBack;
    PlayerMorph.stage = this;
    _shell.queueVisible.addListener(_onQueueVisible);
  }

  /// The queue opens on what is up next, unless its history was asked for.
  void _onQueueVisible() {
    if (_shell.queueVisible.value) return;
    final bool history = _shell.widget.queueShowsHistory &&
        _shell.openPane.value == PlayerPane.queue;
    _queueTab.value = history ? 1 : 0;
  }

  @override
  void dispose() {
    // A replacement player may already have registered its own.
    if (PlayerPanel.backHandler == _onBack) PlayerPanel.backHandler = null;
    if (PlayerMorph.stage == this) PlayerMorph.stage = null;
    _shell.queueVisible.removeListener(_onQueueVisible);
    _queueTab.dispose();
    _lineRoom.dispose();
    super.dispose();
  }

  /// Back leaves the queue, then the lyrics, before it closes the player,
  /// unless the player was opened straight there.
  bool _onBack() {
    final PlayerPane pane = _shell.openPane.value;
    if (pane == PlayerPane.player || pane == _shell.widget.initialPane) {
      return false;
    }
    pane == PlayerPane.queue ? _shell.closeQueue() : _toCover();
    return true;
  }

  void _toCover() => _shell.goToPane(PlayerPane.player);

  void _toggleLyrics() => _shell.goToPane(
        _shell.openPane.value == PlayerPane.lyrics
            ? PlayerPane.player
            : PlayerPane.lyrics,
      );

  void _toggleQueue() => _shell.openPane.value == PlayerPane.queue
      ? _shell.closeQueue()
      : _shell.goToPane(PlayerPane.queue);

  void _onLineSynced(bool synced) {
    final double room = synced ? 1 : 0;
    if (!_lineKnown || MotionPolicy.read(context).reduceMotion) {
      _lineRoom.value = room;
    } else {
      MotionSprings.driveTo(_lineRoom, room, spring: MotionSprings.stage);
    }
    _lineKnown = true;
  }

  void _onVerticalStart(DragStartDetails details) {
    _dragStart = details;
    _dragsQueue = null;
    if (_shell.openPane.value == PlayerPane.queue ||
        _shell.queueOpen.isAnimating) {
      _dragsQueue = true;
      _shell.onQueueDragStart();
    }
  }

  void _onVerticalUpdate(DragUpdateDetails details) {
    if (_dragsQueue == null) {
      final double delta = details.primaryDelta ?? 0;
      if (delta == 0) return;
      _dragsQueue = delta < 0;
      _dragsQueue!
          ? _shell.onQueueDragStart()
          : _shell.onDismissDragStart(_dragStart!);
    }
    _dragsQueue!
        ? _shell.onQueueDragUpdate(details)
        : _shell.onDismissDragUpdate(details);
  }

  void _onVerticalEnd(DragEndDetails details) => switch (_dragsQueue) {
        true => _shell.onQueueDragEnd(details.primaryVelocity ?? 0),
        false => _shell.onDismissDragEnd(details),
        null => null,
      };

  void _onVerticalCancel() => switch (_dragsQueue) {
        true => _shell.onQueueDragEnd(),
        false => _shell.onDismissDragCancel(),
        null => null,
      };

  void _onHorizontalStart(DragStartDetails details) {
    _dragsLyrics = _shell.openPane.value != PlayerPane.queue;
    if (_dragsLyrics) _shell.onLyricsDragStart();
  }

  void _onHorizontalUpdate(DragUpdateDetails details) {
    if (_dragsLyrics) _shell.onLyricsDragUpdate(details);
  }

  void _onHorizontalEnd([double velocity = 0]) {
    if (_dragsLyrics) _shell.onLyricsDragEnd(velocity);
    _dragsLyrics = false;
  }

  @override
  Widget build(BuildContext context) {
    // With this off, sideways swipes belong to the artwork and change tracks.
    final bool swipePanes =
        ref.watch(settingsProvider.select((s) => s.playerSwipeChangesPane));

    // A panel's switch to 120Hz takes a few frames, so it is requested on touch
    // rather than once the page moves.
    return Listener(
      onPointerDown: (_) => DisplayRefreshService.instance.boost120(),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        dragStartBehavior: DragStartBehavior.down,
        onVerticalDragStart: _onVerticalStart,
        onVerticalDragUpdate: _onVerticalUpdate,
        onVerticalDragEnd: _onVerticalEnd,
        onVerticalDragCancel: _onVerticalCancel,
        onHorizontalDragStart: swipePanes ? _onHorizontalStart : null,
        onHorizontalDragUpdate: swipePanes ? _onHorizontalUpdate : null,
        onHorizontalDragEnd: swipePanes
            ? (details) => _onHorizontalEnd(details.primaryVelocity ?? 0)
            : null,
        onHorizontalDragCancel: swipePanes ? _onHorizontalEnd : null,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final layout = PlayerStageLayout(
              size: constraints.biggest,
              insets: MediaQuery.paddingOf(context),
              text: MediaQuery.textScalerOf(context),
              playSize: PlayerTransportRow.playSizeOf(context),
              hasVideo: widget.song.hasVideo,
            );
            _shell.paneTravel = layout.paneTravel;
            return Flow(
              delegate: PlayerStageDelegate(
                layout: layout,
                lyrics: _shell.lyricsOpen,
                queue: _shell.queueOpen,
                lineRoom: _lineRoom,
                open: _open,
                repaint: _repaint,
              ),
              children: [
                for (final piece in PlayerPiece.values)
                  _buildPiece(context, piece, layout),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPiece(
    BuildContext context,
    PlayerPiece piece,
    PlayerStageLayout layout,
  ) {
    final Song song = widget.song;
    final Color accent = widget.accent;
    final Color quiet =
        AppTokens.fgPrimary.withValues(alpha: PlayerTokens.aSecondary);
    return switch (piece) {
      PlayerPiece.surface => IgnorePointer(
          child: ValueListenableBuilder<PlayerBarPose?>(
            valueListenable: PlayerMorph.bar,
            builder: (context, bar, _) => bar == null
                ? const SizedBox.shrink()
                : ColoredBox(color: bar.color),
          ),
        ),
      PlayerPiece.lyrics => _onlyIn(
          const {PlayerPane.lyrics},
          _pane(
            visible: _shell.lyricsVisible,
            built: () => _lyricsBuilt,
            onBuilt: () => _lyricsBuilt = true,
            // Its lines are laid out and lit as it arrives, so a picture of it
            // is out of date, or missing letters, by the time it is shown.
            snapshot: false,
            child: LyricsPane(
              song: song,
              accent: accent,
              paneVisible: _shell.lyricsVisible,
            ),
          ),
        ),
      PlayerPiece.queue => _onlyIn(
          const {PlayerPane.queue},
          // Outside the picture of the list, which must stay whole.
          ClipRect(
            clipper: _ClearOfControls(layout, _shell.queueOpen, _open),
            child: _pane(
              visible: _shell.queueVisible,
              built: () => _queueBuilt,
              onBuilt: () => _queueBuilt = true,
              child: QueuePageList(
                accent: accent,
                tab: _queueTab,
                paneVisible: _shell.queueVisible,
              ),
            ),
          ),
        ),
      PlayerPiece.seek => _notInQueue(PlayerSeekBar(song: song)),
      PlayerPiece.transport =>
        PlayerTransportRow(accent: accent, idleColor: quiet),
      PlayerPiece.line => _onlyIn(
          const {PlayerPane.player},
          _LyricLine(
            song: song,
            accent: accent,
            visible: _shell.lyricLineVisible,
            onTap: () => _shell.goToPane(PlayerPane.lyrics),
            onSynced: _onLineSynced,
          ),
        ),
      PlayerPiece.actions => _StageActions(
          openPane: _shell.openPane,
          accent: accent,
          onLyrics: _toggleLyrics,
          onQueue: _toggleQueue,
        ),
      PlayerPiece.video => _onlyIn(
          const {PlayerPane.player},
          song.hasVideo
              ? VideoModeToggle(
                  accent: accent,
                  audioManager: ref.watch(audioPlayerManagerProvider),
                )
              : const SizedBox.shrink(),
        ),
      PlayerPiece.nowLabel => _onlyIn(
          const {PlayerPane.queue},
          Text(
            context.l10n.queueSectionNowPlaying,
            style: PlayerTokens.sectionLabel(context),
          ),
        ),
      PlayerPiece.timeLeft => _onlyIn(
          const {PlayerPane.queue},
          QueueTimeLeft(accent: accent, visible: _shell.queueVisible),
        ),
      PlayerPiece.artist => _SongText(
          id: song.filename,
          child: ClickableArtistText(
            artist: song.artist,
            style: PlayerTokens.trackSubtitle(context)
                .copyWith(fontSize: PlayerStageLayout.artistSize),
            onArtistTap: (name) => songActionGoToArtistByName(
              context,
              ref,
              name,
              remote: song.isRemote,
            ),
          ),
        ),
      PlayerPiece.title => _SongText(
          id: song.filename,
          child: ShrinkThenWrapText(
            song.title,
            minFontSize: PlayerStageLayout.titleMinSize,
            style: PlayerTokens.nowPlayingTitle(context),
          ),
        ),
      PlayerPiece.heart => FavoriteHeartButton(
          filename: song.filename,
          title: song.title,
          song: song,
          accent: accent,
          inactiveColor: quiet,
        ),
      PlayerPiece.coverBar => _notInQueue(
          PlayerRouteEntrance(child: PlayerCoverTopBar(song: song)),
        ),
      PlayerPiece.queueBar => _onlyIn(
          const {PlayerPane.queue},
          QueuePageBar(onBack: _shell.closeQueue),
        ),
      PlayerPiece.cover => _buildCover(context, layout),
    };
  }

  Widget _buildCover(BuildContext context, PlayerStageLayout layout) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final sizing = ref.watch(settingsProvider.select((s) => s.coverSizingMode));
    return ValueListenableBuilder<PlayerPane>(
      valueListenable: _shell.openPane,
      builder: (context, pane, _) {
        final bool small = pane != PlayerPane.player;
        return Semantics(
          button: small,
          label: small ? context.l10n.playerBackToPlayer : null,
          child: GestureDetector(
            onTap: small ? _toCover : null,
            child: PlayerCoverStage(
              song: widget.song,
              size: layout.coverSide,
              boxWidth: layout.coverBox.width,
              boxHeight: layout.coverBox.height,
              coverSizing: sizing,
              audioManager: audioManager,
              motion: _shell.motion,
              coverKey: _shell.coverKey,
              paneVisible: _shell.nowPlayingVisible,
              small: small,
              reshape: _moves,
              cornerRadius: () => layout.coverRadius(
                _shell.lyricsOpen.value,
                _shell.queueOpen.value,
                _open.value,
                PlayerMorph.bar.value,
              ),
            ),
          ),
        );
      },
    );
  }

  /// Long enough for the first queue or lyrics to load.
  static const Duration _freshFor = Duration(milliseconds: 1200);

  /// A whole list that only exists once needed and travels as a picture.
  Widget _pane({
    required ValueNotifier<bool> visible,
    required bool Function() built,
    required VoidCallback onBuilt,
    required Widget child,
    bool snapshot = true,
  }) =>
      ValueListenableBuilder<bool>(
        valueListenable: visible,
        builder: (context, shown, _) {
          if (shown || _shell.neighboursWarm) onBuilt();
          if (!built()) return const SizedBox.shrink();
          return FrozenPane(
            moving: _shell.paneMoving,
            visible: visible,
            snapshot: snapshot,
            freshFor: _freshFor,
            child: child,
          );
        },
      );

  Widget _notInQueue(Widget child) =>
      _onlyIn(const {PlayerPane.player, PlayerPane.lyrics}, child);

  /// Keeps a faded-out piece away from touches, focus and screen readers.
  Widget _onlyIn(Set<PlayerPane> panes, Widget child) =>
      ValueListenableBuilder<PlayerPane>(
        valueListenable: _shell.openPane,
        child: child,
        builder: (context, pane, child) {
          final bool away = !panes.contains(pane);
          return IgnorePointer(
            ignoring: away,
            child: ExcludeSemantics(
              excluding: away,
              child: ExcludeFocus(excluding: away, child: child!),
            ),
          );
        },
      );
}

/// Title or artist, dissolving into the next song's.
class _SongText extends StatelessWidget {
  final String id;
  final Widget child;

  const _SongText({required this.id, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: MotionPolicy.of(context).duration(PlayerTokens.dBase),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.bottomLeft,
          children: [...previous, if (current != null) current],
        ),
        child: KeyedSubtree(key: ValueKey(id), child: child),
      );
}

/// The line being sung, which opens the rest of them.
class _LyricLine extends StatelessWidget {
  final Song song;
  final Color accent;
  final ValueNotifier<bool> visible;
  final VoidCallback onTap;
  final ValueChanged<bool> onSynced;

  const _LyricLine({
    required this.song,
    required this.accent,
    required this.visible,
    required this.onTap,
    required this.onSynced,
  });

  @override
  Widget build(BuildContext context) => Tooltip(
        message: context.l10n.playerOpenLyrics,
        child: Semantics(
          button: true,
          child: Pressable(
            onTap: onTap,
            // It scrolls itself; its taps belong to the row.
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.centerLeft,
                child: NowPlayingLyricPeek(
                  song: song,
                  accent: accent,
                  paneVisible: visible,
                  onSynced: onSynced,
                  style:
                      PlayerTokens.trackTitle(context).copyWith(color: accent),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Bottom of the page: lyrics on the left, queue on the right, and the next
/// song between them.
class _StageActions extends StatelessWidget {
  final ValueNotifier<PlayerPane> openPane;
  final Color accent;
  final VoidCallback onLyrics;
  final VoidCallback onQueue;

  const _StageActions({
    required this.openPane,
    required this.accent,
    required this.onLyrics,
    required this.onQueue,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final TextStyle title = PlayerTokens.trackSubtitle(context).copyWith(
      color: AppTokens.fgPrimary,
      fontWeight: FontWeight.w600,
    );
    return Row(
      children: [
        _PaneButton(
          openPane: openPane,
          pane: PlayerPane.lyrics,
          icon: AppIcons.lyrics,
          size: 26,
          accent: accent,
          openLabel: l10n.playerOpenLyrics,
          onPressed: onLyrics,
        ),
        Expanded(
          // The open queue says what is next by itself.
          child: ValueListenableBuilder<PlayerPane>(
            valueListenable: openPane,
            builder: (context, pane, child) {
              final bool away = pane == PlayerPane.queue;
              return IgnorePointer(
                  ignoring: away,
                  child: ExcludeSemantics(
                      excluding: away,
                      child: AnimatedOpacity(
                          opacity: away ? 0 : 1,
                          duration: PlayerTokens.dFast,
                          child: child)));
            },
            child: QueueAhead(
              builder: (context, next, _) => next == null
                  ? const SizedBox.shrink()
                  : Tooltip(
                      message: l10n.playerOpenQueue,
                      child: Pressable(
                        onTap: onQueue,
                        child: SizedBox(
                          height: PlayerStageLayout.touchHeight,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                l10n.playerNextLabel,
                                style: PlayerTokens.trackSubtitle(context),
                              ),
                              const SizedBox(width: PlayerTokens.s2),
                              Flexible(
                                child: Text(
                                  next.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: title,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
        _PaneButton(
          openPane: openPane,
          pane: PlayerPane.queue,
          icon: AppIcons.upNext,
          size: 27,
          accent: accent,
          openLabel: l10n.playerOpenQueue,
          onPressed: onQueue,
        ),
      ],
    );
  }
}

/// Opens a pane and, from the same spot, closes it again.
class _PaneButton extends StatelessWidget {
  final ValueNotifier<PlayerPane> openPane;
  final PlayerPane pane;
  final AppIconData icon;
  final double size;
  final Color accent;
  final String openLabel;
  final VoidCallback onPressed;

  const _PaneButton({
    required this.openPane,
    required this.pane,
    required this.icon,
    required this.size,
    required this.accent,
    required this.openLabel,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PlayerPane>(
        valueListenable: openPane,
        builder: (context, open, _) {
          final bool on = open == pane;
          return Semantics(
            toggled: on,
            child: IconButton(
              tooltip: on ? context.l10n.playerBackToPlayer : openLabel,
              icon: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: on ? accent : AppTokens.fgPrimary),
                duration: PlayerTokens.dBase,
                builder: (context, color, _) =>
                    AppIcon(icon, size: size, color: color),
              ),
              onPressed: onPressed,
            ),
          );
        },
      );
}

/// Ends the queue at the controls while it is on its way in or out.
class _ClearOfControls extends CustomClipper<Rect> {
  final PlayerStageLayout layout;
  final Animation<double> queue;
  final Animation<double> open;

  _ClearOfControls(this.layout, this.queue, this.open)
      : super(reclip: Listenable.merge([queue, open]));

  @override
  Rect getClip(Size size) => Rect.fromLTWH(
        0,
        0,
        size.width,
        math.max(
          0,
          layout.queueClearAt(queue.value) -
              layout.queueDrop(open.value, PlayerMorph.bar.value),
        ),
      );

  @override
  bool shouldReclip(_ClearOfControls oldClipper) =>
      oldClipper.layout != layout ||
      oldClipper.queue != queue ||
      oldClipper.open != open;
}
