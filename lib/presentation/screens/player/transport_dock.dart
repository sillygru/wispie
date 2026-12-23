import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../l10n/l10n.dart';
import '../../../models/queue_item.dart';
import '../../../models/song.dart';
import '../../../providers/providers.dart';
import '../../../services/audio_player_manager.dart';
import '../../components/track_progress_bar.dart';
import '../../components/pressable.dart';
import '../../components/transport_controls.dart';
import '../../tokens/player_tokens.dart';
import '../../utils/wide_layout.dart';

/// Pinned transport: seek bar plus controls. Lives in the shell so it stays
/// put — and keeps working — no matter which pane is showing.
class PlayerTransportDock extends ConsumerWidget {
  final Song song;
  final Color accent;
  final EdgeInsets padding;

  /// Repeat-off and share, which work while looking inactive.
  final Color idleColor;

  const PlayerTransportDock({
    super.key,
    required this.song,
    required this.accent,
    required this.padding,
    required this.idleColor,
    this.onOpenQueue,
  });

  /// Adds a line naming the next song, which opens the queue when tapped.
  final VoidCallback? onOpenQueue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final player = audioManager.player;

    // Deliberately sits directly on the backdrop — no card, no border. Nesting
    // the controls inside another surface just stacks boxes on boxes.
    return Padding(
      padding: padding,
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
          _buildControls(context, audioManager, player),
          if (onOpenQueue != null) ...[
            const SizedBox(height: PlayerTokens.s3),
            _NextLine(audioManager: audioManager, onTap: onOpenQueue!),
          ],
        ],
      ),
    );
  }

  Widget _buildControls(
    BuildContext context,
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
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: audioManager.shuffleNotifier,
          builder: (context, on, _) => HopIconButton(
            icon: Icons.shuffle_rounded,
            color: on ? accent : idleColor,
            tooltip: context.l10n.songListShuffle,
            onPressed: audioManager.toggleShuffle,
          ),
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
        RepeatToggleButton(
          loopMode: loopMode,
          accent: accent,
          idleColor: idleColor,
          onChanged: player.setLoopMode,
        ),
      ],
    );
  }
}

class _NextLine extends StatelessWidget {
  final AudioPlayerManager audioManager;
  final VoidCallback onTap;

  const _NextLine({required this.audioManager, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: context.l10n.playerOpenQueue,
      child: Pressable(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: PlayerTokens.s2),
          child: Row(
            children: [
              Expanded(
                child: ValueListenableBuilder<List<QueueItem>>(
                  valueListenable: audioManager.queueNotifier,
                  builder: (context, queue, _) => StreamBuilder<int?>(
                    stream: audioManager.settledCurrentIndexStream,
                    initialData: audioManager.player.currentIndex,
                    builder: (context, snapshot) {
                      final int next = (snapshot.data ?? -1) + 1;
                      final TextStyle title = PlayerTokens.trackTitle(context);
                      return Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: next < queue.length
                                  ? context.l10n.playerNextLabel
                                  : context.l10n.playerPaneQueue,
                              style: title.copyWith(
                                fontWeight: FontWeight.w500,
                                color: Colors.white.withValues(
                                  alpha: PlayerTokens.aSecondary,
                                ),
                              ),
                            ),
                            if (next < queue.length)
                              TextSpan(text: '   ${queue[next].song.title}'),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: title,
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: PlayerTokens.s3),
              Icon(
                Icons.queue_music_rounded,
                size: 24,
                color: Colors.white.withValues(alpha: PlayerTokens.aSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
