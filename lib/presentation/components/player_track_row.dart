import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/settings_provider.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import '../tokens/player_tokens.dart';
import 'app_icon.dart';
import 'song_cover_anchor.dart';
import '../widgets/album_art_image.dart' show StaticAlbumArtImage, coverFitFor;
import '../widgets/audio_visualizer.dart';
import '../widgets/duration_display.dart' show DurationFormatter;

/// The one track row used everywhere in the player — Up Next, the played
/// section above the current track, and the expanded contents of a history
/// snapshot. Using a single row across all three lists is most of what makes
/// the panes feel like one screen rather than three.
class PlayerTrackRow extends ConsumerWidget {
  final Song song;

  /// The currently playing track: accent-tinted, with a visualizer or bars.
  final bool isCurrent;

  /// Already played — dimmed back.
  final bool isPlayed;

  final Color accent;
  final VoidCallback? onTap;
  final VoidCallback? onIndicatorTap;
  final VoidCallback? onLongPress;

  /// Shows the animated bars on the current row (settings.animatedSoundWaveEnabled).
  final bool showAnimatedWave;
  final VisualizerMode visualizerMode;

  /// Trailing slot — a reorder drag handle, an overflow button, or nothing.
  final Widget? trailing;

  /// Ordinal shown in place of the artwork badge, used by history listings.
  final int? index;

  const PlayerTrackRow({
    super.key,
    required this.song,
    required this.accent,
    this.isCurrent = false,
    this.isPlayed = false,
    this.onTap,
    this.onIndicatorTap,
    this.onLongPress,
    this.showAnimatedWave = false,
    this.visualizerMode = VisualizerMode.synced,
    this.trailing,
    this.index,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coverFit = coverFitFor(
      ref.watch(settingsProvider.select((s) => s.coverSizingMode)),
    );
    // Dimmed through the ink: an Opacity around the row is an offscreen pass
    // per row on every frame of a scroll.
    final double dim = isPlayed ? PlayerTokens.aPlayed : 1;
    TextStyle dimmed(TextStyle style) => dim == 1
        ? style
        : style.copyWith(
            color: style.color?.withValues(alpha: style.color!.a * dim),
          );
    final row = Container(
      height: PlayerTokens.rowHeight,
      padding: const EdgeInsets.symmetric(horizontal: PlayerTokens.s4),
      // No outline — the current row is marked by an accent wash and accent
      // title text, not by a border drawn around it.
      decoration: isCurrent
          ? BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: PlayerTokens.brMd,
            )
          : null,
      child: Row(
        children: [
          Opacity(opacity: dim, child: _buildArtwork(coverFit)),
          const SizedBox(width: PlayerTokens.s3),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dimmed(PlayerTokens.trackTitle(context).copyWith(
                    color: isCurrent ? accent : Colors.white,
                  )),
                ),
                const SizedBox(height: 2),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dimmed(PlayerTokens.trackSubtitle(context)),
                ),
              ],
            ),
          ),
          if (song.duration != null) ...[
            const SizedBox(width: PlayerTokens.s2),
            Text(
              DurationFormatter.format(song.duration),
              style: dimmed(PlayerTokens.meta(context)),
            ),
          ],
          if (trailing != null) ...[
            const SizedBox(width: PlayerTokens.s1),
            Opacity(opacity: dim, child: trailing!),
          ],
        ],
      ),
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: PlayerTokens.brMd,
        child: row,
      ),
    );
  }

  Widget _buildArtwork(BoxFit coverFit) {
    // Inside a SongCoverScope, the options menu flies this cover out and back.
    final art = SongCoverAnchor(
      radius: PlayerTokens.rSm,
      child: ClipRRect(
        borderRadius: PlayerTokens.brSm,
        child: SizedBox(
          width: PlayerTokens.artSize,
          height: PlayerTokens.artSize,
          child: Stack(
            fit: StackFit.expand,
            children: [
              StaticAlbumArtImage(
                url: song.coverUrl ?? '',
                filename: song.filename,
                width: PlayerTokens.artSize,
                height: PlayerTokens.artSize,
                fit: coverFit,
              ),
              if (isCurrent)
                GestureDetector(
                  onTap: onIndicatorTap,
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.42),
                    child: Center(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          AnimatedOpacity(
                            opacity: showAnimatedWave ? 1 : 0,
                            duration: AppTokens.dBase,
                            curve: AppTokens.cStandard,
                            child: AudioVisualizer(
                              width: 18,
                              height: 18,
                              color: Colors.white,
                              isPlaying: showAnimatedWave,
                              mode: visualizerMode,
                            ),
                          ),
                          AnimatedOpacity(
                            opacity: showAnimatedWave ? 0 : 1,
                            duration: AppTokens.dBase,
                            curve: AppTokens.cStandard,
                            child: const AppIcon(
                              AppIcons.graphicEq,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (index == null || isCurrent) return art;

    return SizedBox(
      width: PlayerTokens.artSize,
      height: PlayerTokens.artSize,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          art,
          Positioned(
            left: -4,
            top: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: PlayerTokens.brPill,
              ),
              child: Text(
                '${index! + 1}',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
