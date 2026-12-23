import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../models/song.dart';
import '../../../providers/providers.dart';
import '../../components/player_seek_line.dart';
import '../../components/transport_controls.dart';
import '../../tokens/player_tokens.dart';

/// Bottom of the lyrics page: a thin seek line and the three basic controls.
class CompactTransport extends ConsumerWidget {
  final Song song;
  final Color accent;

  const CompactTransport({super.key, required this.song, required this.accent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final player = audioManager.player;
    final Color disabled = Colors.white.withValues(
      alpha: PlayerTokens.aTertiary,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        PlayerTokens.gutter,
        PlayerTokens.s1,
        PlayerTokens.gutter,
        PlayerTokens.s4 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlayerSeekLine(
            player: player,
            accent: accent,
            fallbackTotal: song.duration,
          ),
          const SizedBox(height: PlayerTokens.s2),
          StreamBuilder<SequenceState?>(
            stream: player.sequenceStateStream,
            builder: (context, _) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SkipButton(
                  icon: Icons.skip_previous_rounded,
                  size: PlayerTokens.skipIconSizeCompact,
                  color: player.hasPrevious ? Colors.white : disabled,
                  direction: -1,
                  onTap: player.hasPrevious ? player.seekToPrevious : null,
                ),
                const SizedBox(width: PlayerTokens.s4),
                PlayPauseDisc(
                  audioManager: audioManager,
                  size: PlayerTokens.playControlSizeCompact,
                  travels: false,
                ),
                const SizedBox(width: PlayerTokens.s4),
                SkipButton(
                  icon: Icons.skip_next_rounded,
                  size: PlayerTokens.skipIconSizeCompact,
                  color: player.hasNext ? Colors.white : disabled,
                  direction: 1,
                  onTap: player.hasNext ? player.seekToNext : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
