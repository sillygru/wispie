import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/song.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/audio_player_manager.dart';
import '../../components/track_swipe_switcher.dart';
import '../../player_panel/player_morph.dart';
import '../../tokens/player_tokens.dart';
import '../../widgets/album_art_image.dart';
import '../../widgets/beat_reactive_cover.dart';
import '../../widgets/player_motion.dart';
import 'video_surface.dart';

/// The artwork, or the video surface when the track has video and video mode is
/// on. The toggle lives outside it as [VideoModeToggle], so the pane can hand
/// this the whole leftover box.
///
/// Artwork is square, as it always was. Video is not: it lays out at its own
/// aspect ratio inside the box, so a phone recording stays portrait and a music
/// video stays wide instead of both being letterboxed into the artwork's square.
class PlayerCoverStage extends ConsumerWidget {
  final Song song;

  /// The artwork's side. Also what the video surface falls back to before it
  /// knows its own dimensions.
  final double size;

  /// The whole box the stage may use. Only video spreads into it.
  final double boxWidth;
  final double boxHeight;

  final PlayerCoverSizingMode coverSizing;
  final AudioPlayerManager audioManager;
  final PlayerMotionController motion;
  final GlobalKey coverKey;
  final ValueListenable<bool> paneVisible;

  /// True while the artwork is a thumbnail: tracks then change in place, and
  /// swipes on it do nothing.
  final bool small;

  /// The corner radius while the artwork is being scaled, read on every tick of
  /// [reshape].
  final ValueGetter<double>? cornerRadius;
  final Listenable? reshape;

  const PlayerCoverStage({
    super.key,
    required this.song,
    required this.size,
    required this.boxWidth,
    required this.boxHeight,
    required this.coverSizing,
    required this.audioManager,
    required this.motion,
    required this.coverKey,
    required this.paneVisible,
    this.small = false,
    this.cornerRadius,
    this.reshape,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final beatReactive =
        ref.watch(settingsProvider.select((s) => s.beatReactiveCoverEnabled));
    // With pane swiping on, the cover keeps its track animation but stops
    // claiming horizontal drags, so they move between the panes instead.
    final swipePanes =
        ref.watch(settingsProvider.select((s) => s.playerSwipeChangesPane));

    return ValueListenableBuilder<PlaybackMediaMode>(
      valueListenable: audioManager.effectiveMediaModeNotifier,
      builder: (context, mode, _) {
        final isVideo = mode == PlaybackMediaMode.video;

        return SizedBox(
          width: boxWidth,
          height: boxHeight,
          // Centred outside the switcher, so each branch is free to size itself
          // — which is the whole point for video — and so the switcher still
          // sees two differently-typed children and crossfades between them.
          child: Center(
            child: AnimatedSwitcher(
              duration: PlayerTokens.dBase,
              switchInCurve: PlayerTokens.cStandard,
              child: isVideo
                  ? PlayerVideoSurface(
                      key: ValueKey('video_${song.filename}'),
                      song: song,
                      audioManager: audioManager,
                      paneVisible: paneVisible,
                      frameBuilder: _frameVideo,
                    )
                  : SizedBox(
                      width: size,
                      height: size,
                      child: TrackSwipeSwitcher<Song>(
                        item: song,
                        idOf: (s) => s.filename,
                        audioManager: audioManager,
                        travel: small ? 0.1 : 1.25,
                        fade: small ? 1 : 0,
                        swipeEnabled: !swipePanes && !small,
                        canSwipe: (direction) => direction > 0
                            ? audioManager.player.hasNext
                            : audioManager.player.hasPrevious,
                        onSwipe: (direction) {
                          if (direction > 0) {
                            audioManager.player.seekToNext();
                          } else {
                            audioManager.player.seekToPrevious();
                          }
                        },
                        builder: (context, s, current) => _buildCover(
                          context,
                          beatReactive,
                          forSong: s,
                          current: current,
                        ),
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }

  /// Video is sized to itself rather than boxed into the artwork's square, so
  /// there is nothing to letterbox. Until its shape is known, a square: a guess
  /// would only make things jump.
  Widget _frameVideo(Widget child, double? aspectRatio) {
    final framed = ClipRRect(
      borderRadius: PlayerTokens.brMd,
      child: aspectRatio == null
          ? ColoredBox(
              color: Colors.black.withValues(alpha: 0.55),
              child: Center(child: child),
            )
          : AspectRatio(aspectRatio: aspectRatio, child: child),
    );
    if (aspectRatio != null) return framed;
    return SizedBox(width: size, height: size, child: framed);
  }

  Widget _buildCover(
    BuildContext context,
    bool beatReactive, {
    required Song forSong,
    required bool current,
  }) {
    final BoxFit fit = coverFitFor(coverSizing);
    final Widget art = AlbumArtImage(
      url: forSong.coverUrl ?? '',
      filename: forSong.filename,
      cacheVersion: forSong.mtime,
      width: size,
      height: size,
      fadeDuration: Duration.zero,
      filterQuality: FilterQuality.high,
      memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
      fit: fit,
    );
    PlayerCoverAnchor anchor(Widget child, double radius) => PlayerCoverAnchor(
          key: current ? coverKey : null,
          radius: radius,
          shadow: true,
          fit: fit,
          child: child,
        );
    final radius = cornerRadius;
    final reshape = this.reshape;
    return BeatReactiveCover(
      controller: motion,
      enabled: beatReactive && current,
      child: radius == null || reshape == null
          ? anchor(art, PlayerTokens.rMd)
          : AnimatedBuilder(
              animation: reshape,
              child: art,
              builder: (context, child) => anchor(child!, radius()),
            ),
    );
  }
}
