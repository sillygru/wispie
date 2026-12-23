import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../models/song.dart';
import '../../../providers/providers.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/audio_player_manager.dart';
import '../../components/favorite_heart_button.dart';
import '../../components/pressable.dart';
import '../../components/song_actions.dart';
import '../../components/track_swipe_switcher.dart';
import '../../player_panel/player_morph.dart';
import '../../tokens/player_tokens.dart';
import '../../widgets/album_art_image.dart';
import '../../widgets/beat_reactive_cover.dart';
import '../../widgets/clickable_artist_text.dart';
import '../../widgets/now_playing_lyric_peek.dart';
import '../../widgets/player_motion.dart';
import '../../widgets/shrink_then_wrap_text.dart';
import 'video_surface.dart';

/// Center pane. Content only — the shell owns the backdrop, header, pill and
/// transport dock. Do not add a Scaffold, AppBar or background here.
class NowPlayingPane extends ConsumerStatefulWidget {
  final Song song;
  final Color accent;

  /// Owned by the shell — the cover shares it with the particle field.
  final PlayerMotionController motion;

  /// Marks the artwork box so the shell's glow layer can find it. The glow is
  /// painted up there rather than here so it can spill past this pane.
  final GlobalKey coverKey;

  /// Whether this pane is the one on screen. The pane is kept alive across
  /// swipes, so without this a video would go on decoding behind the Queue.
  final ValueListenable<bool> paneVisible;

  /// Set on phones, where the pane is the whole page: larger type, and the
  /// current lyric line opens the lyrics.
  final VoidCallback? onOpenLyrics;

  const NowPlayingPane({
    super.key,
    required this.song,
    required this.accent,
    required this.motion,
    required this.coverKey,
    required this.paneVisible,
    this.onOpenLyrics,
  });

  @override
  ConsumerState<NowPlayingPane> createState() => _NowPlayingPaneState();
}

class _NowPlayingPaneState extends ConsumerState<NowPlayingPane>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  bool get _phone => widget.onOpenLyrics != null;

  double get _gutter => _phone ? PlayerTokens.gutter : PlayerTokens.s5;

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final audioManager = ref.watch(audioPlayerManagerProvider);
    final coverSizing =
        ref.watch(settingsProvider.select((s) => s.coverSizingMode));

    // The cover is the flexible element: the title block is laid out in full
    // first and the artwork takes whatever is left. Sizing the cover up front
    // and scrolling the overflow is what used to clip the album line.
    return LayoutBuilder(
      builder: (context, constraints) {
        final coverCap = _phone
            ? double.infinity
            : constraints.maxHeight * PlayerTokens.coverMaxFraction;

        return Column(
          children: [
            SizedBox(height: _phone ? PlayerTokens.s2 : PlayerTokens.s4),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: _gutter),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final side = math
                        .min(box.maxWidth, box.maxHeight)
                        .clamp(0.0, coverCap);

                    return _CoverStage(
                      song: widget.song,
                      size: side,
                      boxWidth: box.maxWidth,
                      boxHeight: box.maxHeight,
                      coverSizing: coverSizing,
                      audioManager: audioManager,
                      motion: widget.motion,
                      coverKey: widget.coverKey,
                      paneVisible: widget.paneVisible,
                    );
                  },
                ),
              ),
            ),
            if (widget.song.hasVideo) ...[
              const SizedBox(height: PlayerTokens.s3),
              VideoModeToggle(
                accent: widget.accent,
                audioManager: audioManager,
              ),
            ],
            const SizedBox(height: PlayerTokens.s4),
            _buildTitleBlock(context),
            const SizedBox(height: PlayerTokens.s2),
            if (widget.onOpenLyrics case final openLyrics?)
              _buildLyricRow(context, openLyrics)
            else
              Padding(
                padding: EdgeInsets.symmetric(horizontal: _gutter),
                child: NowPlayingLyricPeek(
                  song: widget.song,
                  accent: widget.accent,
                  paneVisible: widget.paneVisible,
                ),
              ),
            const SizedBox(height: PlayerTokens.s2),
          ],
        );
      },
    );
  }

  /// The line being sung. Songs without timed lyrics keep the way in, which is
  /// also where missing lyrics are looked up.
  Widget _buildLyricRow(BuildContext context, VoidCallback openLyrics) {
    final Color quiet = Colors.white.withValues(alpha: PlayerTokens.aSecondary);
    return Tooltip(
      message: context.l10n.playerOpenLyrics,
      child: Semantics(
        button: true,
        child: Pressable(
          onTap: openLyrics,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: _gutter),
            child: SizedBox(
              height: MediaQuery.textScalerOf(context).scale(_lyricRowHeight),
              child: Row(
                children: [
                  // It scrolls itself; its taps belong to the row.
                  Expanded(
                    child: IgnorePointer(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: NowPlayingLyricPeek(
                          song: widget.song,
                          accent: widget.accent,
                          paneVisible: widget.paneVisible,
                          style: PlayerTokens.trackTitle(context)
                              .copyWith(color: widget.accent),
                          placeholder: Text(
                            context.l10n.settingsPageLyricsTitle,
                            style: PlayerTokens.trackSubtitle(context),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: PlayerTokens.s3),
                  Icon(Icons.lyrics_outlined, size: 22, color: quiet),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const double _lyricRowHeight = 36;

  Widget _buildTitleBlock(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _gutter),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShrinkThenWrapText(
                  widget.song.title,
                  maxLines: 2,
                  minFontSize: _phone ? 22 : 16,
                  style: _phone
                      ? PlayerTokens.nowPlayingTitle(context)
                      : PlayerTokens.paneTitle(context).copyWith(fontSize: 22),
                ),
                const SizedBox(height: PlayerTokens.s1),
                ClickableArtistText(
                  artist: widget.song.artist,
                  style: PlayerTokens.trackSubtitle(context)
                      .copyWith(fontSize: _phone ? 16 : 14),
                  onArtistTap: (artistName) => songActionGoToArtistByName(
                    context,
                    ref,
                    artistName,
                    remote: widget.song.isRemote,
                  ),
                ),
                if (!_phone && widget.song.album.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Pressable(
                    alignment: Alignment.centerLeft,
                    onTap: () => songActionGoToAlbum(context, ref, widget.song),
                    child: Text(
                      widget.song.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PlayerTokens.meta(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: PlayerTokens.s3),
          // The heart sits here rather than only in the quick action row: it
          // is the one action people look for without configuring anything.
          FavoriteHeartButton(
            filename: widget.song.filename,
            title: widget.song.title,
            song: widget.song,
            accent: widget.accent,
            inactiveColor:
                Colors.white.withValues(alpha: PlayerTokens.aSecondary),
          ),
        ],
      ),
    );
  }
}

/// The artwork, or the video surface when the track has video and video mode is
/// on. The toggle lives outside it as [VideoModeToggle], so the pane can hand
/// this the whole leftover box.
///
/// Artwork is square, as it always was. Video is not: it lays out at its own
/// aspect ratio inside the box, so a phone recording stays portrait and a music
/// video stays wide instead of both being letterboxed into the artwork's square.
class _CoverStage extends ConsumerWidget {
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

  const _CoverStage({
    required this.song,
    required this.size,
    required this.boxWidth,
    required this.boxHeight,
    required this.coverSizing,
    required this.audioManager,
    required this.motion,
    required this.coverKey,
    required this.paneVisible,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final beatReactive =
        ref.watch(settingsProvider.select((s) => s.beatReactiveCoverEnabled));
    // With pane swiping on, the cover keeps its track animation but stops
    // claiming horizontal drags, so the pager behind it receives them.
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
                        travel: 1.25,
                        fade: 0,
                        swipeEnabled: !swipePanes,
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
    return BeatReactiveCover(
      controller: motion,
      enabled: beatReactive && current,
      child: PlayerCoverAnchor(
        key: current ? coverKey : null,
        radius: PlayerTokens.rMd,
        shadow: true,
        fit: fit,
        child: AlbumArtImage(
          url: forSong.coverUrl ?? '',
          filename: forSong.filename,
          cacheVersion: forSong.mtime,
          width: size,
          height: size,
          fadeDuration: Duration.zero,
          filterQuality: FilterQuality.high,
          memCacheWidth:
              (size * MediaQuery.devicePixelRatioOf(context)).round(),
          fit: fit,
        ),
      ),
    );
  }
}
