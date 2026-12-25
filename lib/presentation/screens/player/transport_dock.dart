import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../l10n/l10n.dart';
import '../../../models/song.dart';
import '../../../providers/providers.dart';
import '../../../services/audio_player_manager.dart';
import '../../components/track_progress_bar.dart';
import '../../components/transport_controls.dart';
import '../../tokens/player_tokens.dart';
import '../../utils/wide_layout.dart';
import '../../tokens/app_tokens.dart';
import '../../tokens/app_icons.dart';

/// Pinned transport: seek bar plus controls. Lives in the shell so it stays
/// put — and keeps working — no matter which pane is showing.
class PlayerTransportDock extends StatelessWidget {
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
  });

  @override
  Widget build(BuildContext context) {
    // Deliberately sits directly on the backdrop — no card, no border. Nesting
    // the controls inside another surface just stacks boxes on boxes.
    return Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlayerSeekBar(song: song),
          const SizedBox(height: PlayerTokens.s1),
          PlayerTransportRow(accent: accent, idleColor: idleColor),
        ],
      ),
    );
  }
}

/// The song's own seek bar, in whichever style the settings ask for.
class PlayerSeekBar extends ConsumerWidget {
  final Song song;

  const PlayerSeekBar({super.key, required this.song});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(audioPlayerManagerProvider).player;
    // The seek bar follows the playhead several times a second, and it sits in
    // the same layer as the backdrop, the glow and the mote field. Its own
    // boundary keeps those out of its repaints.
    return RepaintBoundary(
      child: StreamBuilder<Duration?>(
        stream: player.durationStream,
        initialData: player.duration,
        builder: (context, snapshot) => TrackProgressBar(
          song: song,
          total: snapshot.data ?? song.duration ?? Duration.zero,
          player: player,
        ),
      ),
    );
  }
}

/// Shuffle, back, play, next, repeat.
class PlayerTransportRow extends ConsumerWidget {
  final Color accent;
  final Color idleColor;

  const PlayerTransportRow({
    super.key,
    required this.accent,
    required this.idleColor,
  });

  static double playSizeOf(BuildContext context) =>
      WideLayout.isCompact(context)
          ? PlayerTokens.playControlSizeCompact
          : PlayerTokens.playControlSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final player = audioManager.player;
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
    final disabled =
        AppTokens.fgPrimary.withValues(alpha: PlayerTokens.aTertiary);
    final compact = WideLayout.isCompact(context);
    final skipSize =
        compact ? PlayerTokens.skipIconSizeCompact : PlayerTokens.skipIconSize;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: audioManager.shuffleNotifier,
          builder: (context, on, _) => HopIconButton(
            icon: AppIcons.shuffle,
            color: on ? accent : idleColor,
            tooltip: context.l10n.songListShuffle,
            onPressed: audioManager.toggleShuffle,
          ),
        ),
        SkipButton(
          icon: AppIcons.skipPreviousSolid,
          size: skipSize,
          color: canSkipPrevious ? AppTokens.fgPrimary : disabled,
          direction: -1,
          onTap: canSkipPrevious ? player.seekToPrevious : null,
        ),
        PlayPauseDisc(
          audioManager: audioManager,
          size: playSizeOf(context),
        ),
        NextFastForwardButton(
          audioManager: audioManager,
          canSkipNext: canSkipNext,
          size: skipSize,
          color: AppTokens.fgPrimary,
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
