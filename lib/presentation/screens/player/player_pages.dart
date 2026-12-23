import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../models/song.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/display_refresh_service.dart';
import '../../components/heading_tabs.dart';
import '../../components/player_page_header.dart';
import '../../motion/frozen_pane.dart';
import '../../player_panel/player_panel.dart';
import '../../tokens/player_tokens.dart';
import 'compact_transport.dart';
import 'lyrics_pane.dart';
import 'player_shell_state.dart';
import 'queue_pane.dart';

/// The phone player: the cover in the middle, lyrics and queue on either side.
/// Both player designs use it and only bring their own [cover].
///
/// Lyrics and queue share one frame: the same header, tabs and transport in the
/// same places, so changing tab only changes what is between them.
class PlayerPages extends ConsumerStatefulWidget {
  final PlayerShellState shell;
  final Song song;
  final Color accent;
  final Widget cover;

  const PlayerPages({
    super.key,
    required this.shell,
    required this.song,
    required this.accent,
    required this.cover,
  });

  @override
  ConsumerState<PlayerPages> createState() => _PlayerPagesState();
}

class _PlayerPagesState extends ConsumerState<PlayerPages> {
  late final ValueNotifier<bool> _history =
      ValueNotifier(_shell.widget.queueShowsHistory);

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

  /// Back leaves a side page for the cover before it closes the player, unless
  /// the player was opened straight on that page.
  bool _onBack() {
    final int page = _shell.pagePosition.value.round();
    if (page == PlayerPane.player.index ||
        page == _shell.widget.initialPane.index) {
      return false;
    }
    _toCover();
    return true;
  }

  void _toCover() => _shell.goToPane(PlayerPane.player.index);

  void _selectTab(int tab) {
    if (tab > 0) _history.value = tab == 2;
    final PlayerPane pane = tab == 0 ? PlayerPane.lyrics : PlayerPane.queue;
    if (_shell.pagePosition.value.round() != pane.index) {
      _shell.jumpToPane(pane.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final swipePanes =
        ref.watch(settingsProvider.select((s) => s.playerSwipeChangesPane));
    // A panel's switch to 120Hz takes a few frames, so it is requested on touch
    // rather than once the page moves.
    return Listener(
      onPointerDown: (_) => DisplayRefreshService.instance.boost120(),
      child: NotificationListener<ScrollNotification>(
        onNotification: _shell.onPagerNotification,
        child: PageView(
          controller: _shell.pageController,
          allowImplicitScrolling: _shell.neighboursWarm,
          // Tracks mode hands swipes to the cover; pages open from the cards
          // under the controls.
          physics: swipePanes
              ? const ClampingScrollPhysics()
              : const NeverScrollableScrollPhysics(),
          children: [
            _sidePage(
              pane: PlayerPane.lyrics,
              visible: _shell.lyricsVisible,
              tabs: _tabs(0),
              child: LyricsPane(
                song: widget.song,
                accent: widget.accent,
                paneVisible: _shell.lyricsVisible,
              ),
            ),
            _PaneTransition(
              position: _shell.pagePosition,
              index: PlayerPane.player.index,
              child: FrozenPane(
                moving: _shell.paneMoving,
                // Not gated on visibility: a track change on another page must
                // finish its cover animation.
                child: _shell.dismissDrag(child: widget.cover),
              ),
            ),
            _sidePage(
              pane: PlayerPane.queue,
              visible: _shell.queueVisible,
              tabs: ValueListenableBuilder<bool>(
                valueListenable: _history,
                builder: (context, history, _) => _tabs(history ? 2 : 1),
              ),
              child: QueuePane(accent: widget.accent, history: _history),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabs(int selected) => HeadingTabs(
        labels: [
          context.l10n.settingsPageLyricsTitle,
          context.l10n.queueTabUpNext,
          context.l10n.queueTabHistory,
        ],
        selected: selected,
        onSelected: _selectTab,
      );

  Widget _sidePage({
    required PlayerPane pane,
    required ValueListenable<bool> visible,
    required Widget tabs,
    required Widget child,
  }) {
    return _PaneTransition(
      position: _shell.pagePosition,
      index: pane.index,
      child: FrozenPane(
        moving: _shell.paneMoving,
        visible: visible,
        snapshot: true,
        child: Padding(
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
          child: Column(
            children: [
              _shell.dismissDrag(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PlayerPageHeader(song: widget.song, onBack: _toCover),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: PlayerTokens.gutter,
                      ),
                      child: tabs,
                    ),
                  ],
                ),
              ),
              Expanded(child: child),
              CompactTransport(song: widget.song, accent: widget.accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// Crossfade + slight parallax for a PageView pane. Always wraps its child
/// (never swaps in and out) so pane state, like lyric scroll position, is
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
      child: child,
      builder: (context, pos, child) {
        final double signed = pos - index;
        final double d = signed.abs().clamp(0.0, 1.0);
        // Eased fade plus a slight recede, so the outgoing pane sinks back
        // into the backdrop rather than sliding off flat.
        return Opacity(
          opacity: 1.0 - Curves.easeOut.transform(d),
          child: FractionalTranslation(
            translation: Offset(signed * 0.2, 0),
            child: Transform.scale(
              scale: 1.0 - 0.04 * Curves.easeOut.transform(d),
              // The pane rasterises once and the switch only transforms that
              // texture; without the boundary the fade and the recede repainted
              // the whole page on every frame of the move.
              child: RepaintBoundary(child: child),
            ),
          ),
        );
      },
    );
  }
}
