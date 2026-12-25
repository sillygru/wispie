// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../services/online_music_service.dart';
import '../components/app_feedback.dart';
import '../utils/youtube_error_message.dart';
import '../../domain/models/play_source.dart';
import 'song_list_item.dart';

/// One YouTube track, the way every online surface draws it.
///
/// The search list, an album, a playlist and an artist page all show the same
/// row as the library, with the view count after the artist.
class OnlineTrackRow extends ConsumerWidget {
  final OnlineTrack track;

  /// What playing this row queues: the list it was tapped in.
  final List<OnlineTrack> queue;

  const OnlineTrackRow({
    super.key,
    required this.track,
    required this.queue,
  });

  static String subtitleOf(BuildContext context, OnlineTrack track) => [
        track.artist.isEmpty ? context.l10n.metaUnknownArtist : track.artist,
        if (track.viewCountText != null) track.viewCountText!,
      ].join(', ');

  static Future<void> play(
    BuildContext context,
    WidgetRef ref,
    OnlineTrack track,
    List<OnlineTrack> queue,
  ) async {
    final song = track.toSong();
    try {
      await ref.read(userDataProvider.notifier).cacheRemoteSong(song);
      await ref.read(audioPlayerManagerProvider).playSong(
            song,
            contextQueue: queue.map((item) => item.toSong()).toList(),
            origin: PlayOrigin.online,
          );
    } on Object catch (error) {
      if (!context.mounted) return;
      appSnack(
        context,
        YouTubeErrorMessage.forError(error, context.l10n),
        tone: AppTone.danger,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = track.toSong();
    return SongListItem(
      song: song,
      subtitle: subtitleOf(context, track),
      onBeforeSelect: () => _remember(ref, song),
      onTap: () => play(context, ref, track, queue),
    );
  }

  /// A selected track can reach a playlist or favorites before it is played,
  /// and those need the catalogue row behind the filename.
  static void _remember(WidgetRef ref, Song song) {
    unawaited(ref.read(userDataProvider.notifier).cacheRemoteSong(song));
  }
}
