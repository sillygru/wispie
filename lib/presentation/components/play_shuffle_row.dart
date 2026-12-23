import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/play_source.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';
import 'app_icon.dart';
import 'app_round_button.dart';
import 'pressable.dart';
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

/// The two wide buttons at the top of an album, artist or playlist.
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
      children: [
        Expanded(
          child: CollectionPlayAction(
            songs: songs,
            playlistId: playlistId,
            origin: origin,
            builder: (context, playing, onTap) => _WideButton(
              label: playing ? l10n.songListPause : l10n.songListPlay,
              solid: true,
              glyph: (color) => PlayPauseMorphIcon(
                playing: playing,
                size: 24,
                color: color,
              ),
              onTap: onTap,
            ),
          ),
        ),
        const SizedBox(width: AppTokens.s3),
        Expanded(
          child: _WideButton(
            label: l10n.songListShuffle,
            glyph: (color) => AppIcon(
              AppIcons.shuffle,
              size: AppTokens.iconMd,
              color: color,
              strokeWidth: AppTokens.iconStrokeEmphasis,
            ),
            onTap: songs.isEmpty
                ? null
                : () => audioManager.shuffleAndPlay(
                      songs,
                      saveSnapshot: false,
                      origin: origin,
                    ),
          ),
        ),
      ],
    );
  }
}

class _WideButton extends StatelessWidget {
  final String label;
  final Widget Function(Color color) glyph;
  final bool solid;
  final VoidCallback? onTap;

  const _WideButton({
    required this.label,
    required this.glyph,
    required this.onTap,
    this.solid = false,
  });

  static const double _height = 54;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Color foreground = solid ? palette.onInk : palette.ink;
    return Semantics(
      button: true,
      child: Pressable(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? AppTokens.aTertiary : 1,
          child: Container(
            height: _height,
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s3),
            decoration: BoxDecoration(
              color: solid ? palette.ink : AppTokens.surface(2),
              borderRadius: AppTokens.brLg,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                glyph(foreground),
                const SizedBox(width: AppTokens.s2),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        AppTokens.rowTitle(context).copyWith(color: foreground),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
