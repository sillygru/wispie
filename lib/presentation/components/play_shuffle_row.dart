import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/play_source.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import 'app_icon.dart';
import 'app_round_button.dart';
import 'transport_controls.dart';

/// Plays [songs] from the top, or pauses and resumes when they are already the
/// queue. The one place a collection's play button decides what a tap means.
class CollectionPlayAction extends ConsumerWidget {
  final List<Song> songs;
  final String? playlistId;
  final PlayOrigin origin;
  final Widget Function(
    BuildContext context,
    bool playing,
    VoidCallback? onTap,
  ) builder;

  const CollectionPlayAction({
    super.key,
    required this.songs,
    required this.origin,
    required this.builder,
    this.playlistId,
  });

  /// A round play button for one album among several.
  static Widget round({
    required List<Song> songs,
    required PlayOrigin origin,
    required bool solid,
    String? playlistId,
    double size = 42,
  }) =>
      CollectionPlayAction(
        songs: songs,
        playlistId: playlistId,
        origin: origin,
        builder: (context, playing, onTap) => AppRoundButton(
          size: size,
          solid: solid,
          tooltip:
              playing ? context.l10n.songListPause : context.l10n.songListPlay,
          glyphBuilder: (color) => PlayPauseMorphIcon(
            playing: playing,
            size: size * 0.5,
            color: color,
          ),
          onTap: onTap,
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    return CollectionPlaybackBuilder(
      audioManager: audioManager,
      songs: songs,
      builder: (context, isCurrent, playing) => builder(
        context,
        isCurrent && playing,
        songs.isEmpty
            ? null
            : () {
                if (isCurrent) {
                  audioManager.togglePlayPause();
                  return;
                }
                audioManager.replaceQueue(
                  songs,
                  playlistId: playlistId,
                  forceLinear: true,
                  clearCurrentSong: true,
                  origin: origin,
                );
              },
      ),
    );
  }
}

/// Shuffle and the play disc at the end of a page's heading.
class PlayShuffleRow extends ConsumerWidget {
  final List<Song> songs;
  final String? playlistId;
  final PlayOrigin origin;

  const PlayShuffleRow({
    super.key,
    required this.songs,
    required this.origin,
    this.playlistId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final l10n = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: l10n.songListShuffle,
          icon: const AppIcon(AppIcons.shuffle, size: AppTokens.iconLg),
          onPressed: songs.isEmpty
              ? null
              : () => audioManager.shuffleAndPlay(
                    songs,
                    saveSnapshot: false,
                    origin: origin,
                  ),
        ),
        const SizedBox(width: AppTokens.s2),
        CollectionPlayAction.round(
          songs: songs,
          playlistId: playlistId,
          origin: origin,
          solid: true,
          size: _playSize,
        ),
      ],
    );
  }

  static const double _playSize = 56;
}
