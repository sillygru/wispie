import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../models/song.dart';
import '../../providers/settings_provider.dart';
import '../widgets/basic_progress_bar.dart';
import '../widgets/reactive_waveform_progress_bar.dart';
import '../widgets/waveform_progress_bar.dart';
import '../../services/ui_position_source.dart';

/// Seek bar shared by both player shells.
///
/// A streamed track draws its waveform from the download as it arrives, so the
/// bars fill in from the left while the rest of the track is still on its way.
class TrackProgressBar extends ConsumerWidget {
  const TrackProgressBar({
    super.key,
    required this.song,
    required this.total,
    required this.player,
  });

  final Song song;
  final Duration total;
  final AudioPlayer player;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = ref.watch(settingsProvider.select((s) => s.progressBarType));
    final filename = song.filename;
    final youtubeId = song.isYoutube ? song.remoteId : null;
    final streamed = youtubeId != null && youtubeId.isNotEmpty;

    if (type == ProgressBarType.basic || (!song.isLocal && !streamed)) {
      return BasicProgressBar(
        key: ValueKey('basic_$filename'),
        player: player,
        total: total,
        onSeek: player.seek,
      );
    }

    final path = song.isLocal ? song.url : '';
    if (type == ProgressBarType.reactive) {
      return ReactiveWaveformProgressBar(
        key: ValueKey('reactive_$filename'),
        filename: filename,
        path: path,
        youtubeId: streamed ? youtubeId : null,
        progress: player.position,
        total: total,
        positionStream: player.uiPositionStream,
        onSeek: player.seek,
      );
    }
    return WaveformProgressBar(
      key: ValueKey('waveform_$filename'),
      filename: filename,
      path: path,
      youtubeId: streamed ? youtubeId : null,
      progress: player.position,
      total: total,
      positionStream: player.uiPositionStream,
      onSeek: player.seek,
    );
  }
}
