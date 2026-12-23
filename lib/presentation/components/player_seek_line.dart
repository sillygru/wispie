import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../services/ui_position_source.dart';
import '../tokens/player_tokens.dart';
import '../widgets/duration_display.dart' show DurationFormatter;
import 'bar_seek_track.dart';

/// Thin seek bar with the time on either side, for the player pages where the
/// waveform would compete with the content.
class PlayerSeekLine extends StatelessWidget {
  final AudioPlayer player;
  final Duration? fallbackTotal;
  final Color accent;

  const PlayerSeekLine({
    super.key,
    required this.player,
    required this.accent,
    this.fallbackTotal,
  });

  static const double _hitHeight = 28;

  @override
  Widget build(BuildContext context) {
    final TextStyle style = PlayerTokens.meta(context).copyWith(
      color: Colors.white.withValues(alpha: PlayerTokens.aSecondary),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return SizedBox(
      height: _hitHeight,
      child: Row(
        children: [
          StreamBuilder<Duration>(
            stream: player.uiPositionStream,
            initialData: player.position,
            builder: (context, snapshot) => Text(
              DurationFormatter.clock(snapshot.data ?? Duration.zero),
              style: style,
            ),
          ),
          const SizedBox(width: PlayerTokens.s3),
          Expanded(
            child: BarSeekTrack(
              player: player,
              accent: accent,
              trackColor: Colors.white.withValues(alpha: 0.18),
              thickness: 4,
              alignment: Alignment.center,
              interactive: true,
            ),
          ),
          const SizedBox(width: PlayerTokens.s3),
          StreamBuilder<Duration?>(
            stream: player.durationStream,
            initialData: player.duration,
            builder: (context, snapshot) => Text(
              DurationFormatter.clock(
                snapshot.data ?? fallbackTotal ?? Duration.zero,
              ),
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}
