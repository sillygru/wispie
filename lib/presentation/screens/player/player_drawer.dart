import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../l10n/l10n.dart';
import '../../../models/queue_item.dart';
import '../../../providers/providers.dart';
import '../../components/heading_tabs.dart';
import '../../components/transport_controls.dart';
import '../../motion/frozen_pane.dart';
import '../../motion/motion.dart';
import '../../tokens/app_palette.dart';
import '../../tokens/player_tokens.dart';
import '../../widgets/album_art_image.dart';
import 'player_shell_state.dart';
import 'queue_actions.dart';
import 'queue_pane.dart';

/// The queue, docked at the bottom of the phone player. Closed it shows the
/// next song; pulled up it is the whole list.
class PlayerDrawer extends StatefulWidget {
  final PlayerShellState shell;
  final Color accent;
  final ValueNotifier<bool> history;

  const PlayerDrawer({
    super.key,
    required this.shell,
    required this.accent,
    required this.history,
  });

  /// What stays in view when closed, above the system inset.
  static const double peekHeight = 88;

  @override
  State<PlayerDrawer> createState() => _PlayerDrawerState();
}

class _PlayerDrawerState extends State<PlayerDrawer> {
  /// Built ahead of the first pull once the player has settled, and kept.
  bool _listBuilt = false;

  PlayerShellState get _shell => widget.shell;

  @override
  Widget build(BuildContext context) {
    final double bottomInset = MediaQuery.paddingOf(context).bottom;
    const radius = BorderRadius.vertical(
      top: Radius.circular(PlayerTokens.rSheetFlight),
    );

    return Material(
      color: context.palette.pageTop,
      elevation: 12,
      shadowColor: Colors.black,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: ValueListenableBuilder<bool>(
              valueListenable: _shell.queueVisible,
              builder: (context, visible, _) {
                _listBuilt = _listBuilt || visible || _shell.neighboursWarm;
                if (!_listBuilt) return const SizedBox.shrink();
                return FadeTransition(
                  opacity: _shell.drawer,
                  child: FrozenPane(
                    moving: _shell.paneMoving,
                    visible: _shell.queueVisible,
                    snapshot: true,
                    child: Column(
                      children: [
                        _handleArea(
                          child: _DrawerHeader(
                            accent: widget.accent,
                            history: widget.history,
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(bottom: bottomInset),
                            child: QueuePane(
                              accent: widget.accent,
                              history: widget.history,
                              paneVisible: _shell.queueVisible,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: PlayerDrawer.peekHeight,
            child: AnimatedBuilder(
              animation: _shell.drawer,
              builder: (context, child) {
                final double open = _shell.drawer.value;
                return IgnorePointer(
                  ignoring: open > 0.5,
                  child: Opacity(
                    // Gone early, so it never reads through the list.
                    opacity: (1 - open * 3).clamp(0.0, 1.0),
                    child: child,
                  ),
                );
              },
              child: _handleArea(
                onTap: () => _shell.goToPane(PlayerPane.queue),
                child: const _DrawerPeek(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _handleArea({required Widget child, VoidCallback? onTap}) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTap: onTap,
        onVerticalDragStart: _shell.onDrawerDragStart,
        onVerticalDragUpdate: _shell.onDrawerDragUpdate,
        onVerticalDragEnd: _shell.onDrawerDragEnd,
        onVerticalDragCancel: _shell.onDrawerDragCancel,
        child: child,
      );
}

class _DrawerHandle extends StatelessWidget {
  const _DrawerHandle();

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(top: PlayerTokens.s2),
        decoration: BoxDecoration(
          color: context.palette.ink.withValues(alpha: 0.28),
          borderRadius: PlayerTokens.brPill,
        ),
      );
}

/// The next song, waiting under the controls.
class _DrawerPeek extends ConsumerWidget {
  const _DrawerPeek();

  static const double _coverSize = 44;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final manager = ref.watch(audioPlayerManagerProvider);
    final TextStyle quiet = PlayerTokens.meta(context).copyWith(
      color: Colors.white.withValues(alpha: PlayerTokens.aSecondary),
    );

    return Column(
      children: [
        const _DrawerHandle(),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: PlayerTokens.gutter,
            ),
            child: ValueListenableBuilder<List<QueueItem>>(
              valueListenable: manager.queueNotifier,
              builder: (context, queue, _) => StreamBuilder<int?>(
                stream: manager.settledCurrentIndexStream,
                initialData: manager.player.currentIndex,
                builder: (context, snapshot) {
                  final int next = (snapshot.data ?? -1) + 1;
                  final song = next < queue.length ? queue[next].song : null;
                  return Row(
                    children: [
                      if (song == null)
                        SizedBox.square(
                          dimension: _coverSize,
                          child: Icon(
                            Icons.queue_music_rounded,
                            color: quiet.color,
                          ),
                        )
                      else
                        AlbumArtImage(
                          url: song.coverUrl ?? '',
                          filename: song.filename,
                          cacheVersion: song.mtime,
                          width: _coverSize,
                          height: _coverSize,
                          borderRadius: PlayerTokens.rSm,
                        ),
                      const SizedBox(width: PlayerTokens.s3),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l10n.queueTabUpNext, style: quiet),
                            Text(
                              song?.title ?? l10n.playerOpenQueue,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PlayerTokens.trackTitle(context),
                            ),
                          ],
                        ),
                      ),
                      if (song != null) ...[
                        const SizedBox(width: PlayerTokens.s3),
                        Text(
                          l10n.queueSongCount(queue.length - next),
                          style: quiet,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Which list is open, and what can be done with the whole of it.
class _DrawerHeader extends ConsumerWidget {
  final Color accent;
  final ValueNotifier<bool> history;

  const _DrawerHeader({required this.accent, required this.history});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final manager = ref.watch(audioPlayerManagerProvider);
    final player = manager.player;
    final Color idle = Colors.white.withValues(alpha: PlayerTokens.aSecondary);

    return Column(
      children: [
        const _DrawerHandle(),
        Padding(
          padding: const EdgeInsets.only(
            left: PlayerTokens.gutter,
            right: PlayerTokens.s1,
          ),
          child: Row(
            children: [
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: history,
                  builder: (context, showHistory, _) => HeadingTabs(
                    labels: [l10n.queueTabUpNext, l10n.queueTabHistory],
                    selected: showHistory ? 1 : 0,
                    onSelected: (index) => history.value = index == 1,
                  ),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: manager.shuffleNotifier,
                builder: (context, on, _) => HopIconButton(
                  icon: Icons.shuffle_rounded,
                  color: on ? accent : idle,
                  tooltip: l10n.songListShuffle,
                  onPressed: manager.toggleShuffle,
                ),
              ),
              StreamBuilder<LoopMode>(
                stream: player.loopModeStream,
                initialData: player.loopMode,
                builder: (context, snapshot) => RepeatToggleButton(
                  loopMode: snapshot.data ?? LoopMode.off,
                  accent: accent,
                  idleColor: idle,
                  onChanged: player.setLoopMode,
                ),
              ),
              PopupMenuButton<VoidCallback>(
                tooltip: l10n.playerQueueOptions,
                icon: Icon(Icons.more_vert_rounded, color: idle),
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: () => saveQueueAsPlaylist(context, ref),
                    child: Text(l10n.queueSaveAsPlaylist),
                  ),
                  PopupMenuItem(
                    value: () {
                      MotionHaptics.selection();
                      manager.shuffleUpcoming();
                    },
                    child: Text(l10n.queueShuffleUpcomingTooltip),
                  ),
                  PopupMenuItem(
                    value: () => confirmClearUpcoming(context, ref),
                    child: Text(l10n.queueClearUpcomingTooltip),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
