import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/song.dart';
import '../../../providers/providers.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/display_refresh_service.dart';
import '../../components/player_page_header.dart';
import '../../components/player_seek_line.dart';
import '../../components/player_segmented_pill.dart';
import '../../motion/frozen_pane.dart';
import '../../player_panel/player_panel.dart';
import '../../tokens/player_tokens.dart';
import 'compact_transport.dart';
import 'lyrics_pane.dart';
import 'now_playing_pane.dart';
import 'player_drawer.dart';
import 'player_shell_state.dart';
import 'transport_dock.dart';

/// The phone player: the cover page, the lyrics beside it, and the queue in a
/// drawer that rises over both. Both player designs use it and only bring their
/// own backdrop. It fills the window and keeps clear of the system bars itself.
class PlayerPages extends ConsumerStatefulWidget {
  final PlayerShellState shell;
  final Song song;
  final Color accent;

  const PlayerPages({
    super.key,
    required this.shell,
    required this.song,
    required this.accent,
  });

  @override
  ConsumerState<PlayerPages> createState() => _PlayerPagesState();
}

class _PlayerPagesState extends ConsumerState<PlayerPages> {
  late final ValueNotifier<bool> _history =
      ValueNotifier(_shell.widget.queueShowsHistory);

  /// Null until a drag on the cover page shows which way it is going.
  bool? _dragsDrawer;
  DragStartDetails? _dragStart;

  PlayerShellState get _shell => widget.shell;

  @override
  void initState() {
    super.initState();
    PlayerPanel.backHandler = _onBack;
  }

  @override
  void dispose() {
    // A replacement player may already have registered its own.
    if (PlayerPanel.backHandler == _onBack) PlayerPanel.backHandler = null;
    _history.dispose();
    super.dispose();
  }

  /// Back leaves the queue, then the lyrics, before it closes the player,
  /// unless the player was opened straight there.
  bool _onBack() {
    final PlayerPane pane = _shell.openPane;
    if (pane == PlayerPane.player || pane == _shell.widget.initialPane) {
      return false;
    }
    pane == PlayerPane.queue ? _shell.closeDrawer() : _toCover();
    return true;
  }

  void _toCover() => _shell.goToPane(PlayerPane.player);

  /// Down pulls the player away, up pulls the queue in.
  Widget _coverDrag({required Widget child}) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        dragStartBehavior: DragStartBehavior.down,
        onVerticalDragStart: (details) {
          _dragsDrawer = null;
          _dragStart = details;
        },
        onVerticalDragUpdate: (details) {
          final double delta = details.primaryDelta ?? 0;
          if (_dragsDrawer == null) {
            if (delta == 0) return;
            _dragsDrawer = delta < 0;
            final start = _dragStart!;
            _dragsDrawer!
                ? _shell.onDrawerDragStart(start)
                : _shell.onDismissDragStart(start);
          }
          _dragsDrawer!
              ? _shell.onDrawerDragUpdate(details)
              : _shell.onDismissDragUpdate(details);
        },
        onVerticalDragEnd: (details) => switch (_dragsDrawer) {
          true => _shell.onDrawerDragEnd(details),
          false => _shell.onDismissDragEnd(details),
          null => null,
        },
        onVerticalDragCancel: () => switch (_dragsDrawer) {
          true => _shell.onDrawerDragCancel(),
          false => _shell.onDismissDragCancel(),
          null => null,
        },
        child: child,
      );

  /// A pull down on the lyrics header goes back to the cover.
  Widget _pullToCover({required Widget child}) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 150) _toCover();
        },
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final EdgeInsets insets = MediaQuery.paddingOf(context);
    final double peek = PlayerDrawer.peekHeight + insets.bottom;
    const double seekLine = PlayerSeekLine.height + PlayerTokens.s2;
    final double drawerTop = insets.top + PlayerPageHeader.height + seekLine;

    // A panel's switch to 120Hz takes a few frames, so it is requested on touch
    // rather than once the page moves.
    return Listener(
      onPointerDown: (_) => DisplayRefreshService.instance.boost120(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double height = constraints.maxHeight - drawerTop;
          final double travel = (height - peek).clamp(1.0, double.infinity);
          _shell.drawerTravel = travel;
          return Stack(
            children: [
              Positioned.fill(
                bottom: peek,
                child: _FadeWithDrawer(
                  drawer: _shell.drawer,
                  whenOpen: false,
                  child: _buildPager(insets.top),
                ),
              ),
              Positioned(
                top: insets.top,
                left: 0,
                right: 0,
                child: _FadeWithDrawer(
                  drawer: _shell.drawer,
                  whenOpen: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragStart: _shell.onDrawerDragStart,
                    onVerticalDragUpdate: _shell.onDrawerDragUpdate,
                    onVerticalDragEnd: _shell.onDrawerDragEnd,
                    onVerticalDragCancel: _shell.onDrawerDragCancel,
                    child: Column(
                      children: [
                        PlayerPageHeader(song: widget.song, onBack: _toCover),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            PlayerTokens.gutter,
                            0,
                            PlayerTokens.gutter,
                            PlayerTokens.s2,
                          ),
                          child: PlayerSeekLine(
                            player:
                                ref.watch(audioPlayerManagerProvider).player,
                            accent: widget.accent,
                            fallbackTotal: widget.song.duration,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: drawerTop,
                left: 0,
                right: 0,
                height: height,
                child: AnimatedBuilder(
                  animation: _shell.drawer,
                  builder: (context, child) => Transform.translate(
                    offset: Offset(0, (1 - _shell.drawer.value) * travel),
                    child: child,
                  ),
                  child: RepaintBoundary(
                    child: PlayerDrawer(
                      shell: _shell,
                      accent: widget.accent,
                      history: _history,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPager(double topInset) {
    final swipePanes =
        ref.watch(settingsProvider.select((s) => s.playerSwipeChangesPane));
    return NotificationListener<ScrollNotification>(
      onNotification: _shell.onPagerNotification,
      child: PageView(
        controller: _shell.pageController,
        allowImplicitScrolling: _shell.neighboursWarm,
        // Tracks mode hands swipes to the cover; the lyrics open from the line
        // under the title.
        physics: swipePanes
            ? const ClampingScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        children: [
          _PaneTransition(
            position: _shell.pagePosition,
            index: PlayerPane.lyrics.index,
            child: FrozenPane(
              moving: _shell.paneMoving,
              visible: _shell.lyricsVisible,
              snapshot: true,
              child: Padding(
                padding: EdgeInsets.only(top: topInset),
                child: _buildLyricsPage(),
              ),
            ),
          ),
          _PaneTransition(
            position: _shell.pagePosition,
            index: PlayerPane.player.index,
            child: FrozenPane(
              moving: _shell.paneMoving,
              // Not gated on visibility: a track change on another page must
              // finish its cover animation.
              child: Padding(
                padding: EdgeInsets.only(top: topInset),
                child: _coverDrag(child: _buildCoverPage()),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsPage() => Column(
        children: [
          _pullToCover(
            child: PlayerPageHeader(song: widget.song, onBack: _toCover),
          ),
          Expanded(
            child: LyricsPane(
              song: widget.song,
              accent: widget.accent,
              paneVisible: _shell.lyricsVisible,
            ),
          ),
          CompactTransport(song: widget.song, accent: widget.accent),
        ],
      );

  Widget _buildCoverPage() => Column(
        children: [
          PlayerRouteEntrance(child: PlayerCoverTopBar(song: widget.song)),
          Expanded(
            child: NowPlayingPane(
              song: widget.song,
              accent: widget.accent,
              motion: _shell.motion,
              coverKey: _shell.coverKey,
              paneVisible: _shell.nowPlayingVisible,
              onOpenLyrics: () => _shell.goToPane(PlayerPane.lyrics),
            ),
          ),
          PlayerTransportDock(
            song: widget.song,
            accent: widget.accent,
            idleColor: Colors.white.withValues(alpha: PlayerTokens.aSecondary),
            padding: const EdgeInsets.fromLTRB(
              PlayerTokens.gutter,
              PlayerTokens.s1,
              PlayerTokens.gutter,
              PlayerTokens.s4,
            ),
          ),
        ],
      );
}

/// Shows its child only while the queue drawer is open, or only while it is
/// closed, crossing over as the drawer travels.
class _FadeWithDrawer extends StatelessWidget {
  final Animation<double> drawer;
  final bool whenOpen;
  final Widget child;

  const _FadeWithDrawer({
    required this.drawer,
    required this.whenOpen,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: drawer,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final double open = drawer.value;
        // The page stays until the drawer has all but covered it, and is gone
        // before the header arrives, so they never overprint.
        final double opacity =
            (whenOpen ? (open - 0.75) * 4 : 1 - open / 0.75).clamp(0.0, 1.0);
        return IgnorePointer(
          ignoring: opacity < 0.5,
          child: ExcludeSemantics(
            excluding: opacity == 0,
            child: Opacity(opacity: opacity, child: child),
          ),
        );
      },
    );
  }
}

/// Crossfade with a slight parallax for a page of the pager. Always wraps its
/// child (never swaps in and out) so page state, like lyric scroll position, is
/// kept. Opacity 1.0 paints directly with no extra layer.
class _PaneTransition extends StatelessWidget {
  final ValueListenable<double> position;
  final int index;
  final Widget child;

  const _PaneTransition({
    required this.position,
    required this.index,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: position,
      child: RepaintBoundary(child: child),
      builder: (context, pos, child) {
        final double signed = pos - index;
        final double away = signed.abs().clamp(0.0, 1.0);
        return Opacity(
          opacity: 1.0 - Curves.easeOut.transform(away),
          child: FractionalTranslation(
            translation: Offset(signed * 0.2, 0),
            child: child,
          ),
        );
      },
    );
  }
}
