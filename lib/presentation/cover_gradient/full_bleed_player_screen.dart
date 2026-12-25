import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/song.dart';
import '../../providers/settings_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/audio_player_manager.dart';
import '../components/player_page_header.dart';
import '../components/player_segmented_pill.dart';
import '../components/pressable.dart';
import '../components/favorite_heart_button.dart';
import '../components/song_actions.dart';
import '../components/track_swipe_switcher.dart';
import '../motion/frozen_pane.dart';
import '../motion/motion.dart';
import '../player_panel/player_morph.dart';
import '../tokens/player_tokens.dart';
import '../../l10n/l10n.dart';
import '../utils/wide_layout.dart';
import '../widgets/album_art_image.dart';
import '../widgets/ambient_background.dart';
import '../widgets/beat_particle_field.dart';
import '../widgets/blurred_cover_raster.dart';
import '../widgets/clickable_artist_text.dart';
import '../widgets/now_playing_lyric_peek.dart';
import '../widgets/shrink_then_wrap_text.dart';
import '../screens/player/lyrics_pane.dart';
import '../screens/player/player_stage.dart';
import '../screens/player/queue_pane.dart';
import '../screens/player/player_shell_state.dart';
import '../screens/player/transport_dock.dart';
import '../screens/player/video_surface.dart';
import 'cover_blur_background.dart';
import '../tokens/app_tokens.dart';

/// Single kill-switch for the full-bleed particle layer.
const bool kFullBleedParticlesEnabled = true;

/// Full-bleed cover player: the same panes, laid out around the artwork.
class FullBleedPlayerScreen extends PlayerShell {
  const FullBleedPlayerScreen({
    super.key,
    super.initialPane = PlayerPane.player,
    super.queueShowsHistory = false,
  });

  @override
  ConsumerState<FullBleedPlayerScreen> createState() =>
      _FullBleedPlayerScreenState();
}

class _FullBleedPlayerScreenState
    extends PlayerShellState<FullBleedPlayerScreen> {
  final GlobalKey _shellKey = GlobalKey(debugLabel: 'fullbleed shell');

  @override
  String get wakeLockReason => 'full_bleed_player_lyrics';

  @override
  Color get backgroundColor => Colors.black;

  Widget _buildDock(Song song, Color accent) {
    final compact = WideLayout.isCompact(context);
    final gutter = WideLayoutGutter.of(context);
    return PlayerTransportDock(
      song: song,
      accent: accent,
      // Brighter than a disabled skip button, so these don't read as disabled.
      idleColor: AppTokens.fgPrimary.withValues(alpha: PlayerTokens.aSecondary),
      padding: EdgeInsets.fromLTRB(
        gutter,
        PlayerTokens.s2,
        gutter,
        (compact ? PlayerTokens.s4 : PlayerTokens.s6) +
            MediaQuery.paddingOf(context).bottom,
      ),
    );
  }

  @override
  Widget buildBody(BuildContext context, Song song, Color accent) {
    final bool particlesAllowed = kFullBleedParticlesEnabled &&
        !reduceMotion &&
        ref.watch(
            settingsProvider.select((s) => s.beatReactiveParticlesEnabled));
    final bool isWide = WideLayout.isWide(context);
    syncLayout(isWide: isWide);
    if (!isWide) return _buildPhone(song, accent, particles: particlesAllowed);
    final bool isNeutral = ref.watch(
      themeProvider.select((t) => t.isTrackNeutral),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final double screenH = constraints.maxHeight <= 0
            ? MediaQuery.sizeOf(context).height
            : constraints.maxHeight;
        final double coverH = (screenH * 0.58).clamp(280.0, 620.0);

        return Stack(
          key: _shellKey,
          children: [
            Positioned.fill(
              child: CoverBlurBackground(
                coverUrl: song.coverUrl ?? '',
                filename: song.filename,
                accent: accent,
                isNeutral: isNeutral,
              ),
            ),
            if (particlesAllowed)
              Positioned(
                top: coverH,
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: BeatParticleField(
                      controller: motion,
                      accent: accent,
                      opacity: 0.55,
                    ),
                  ),
                ),
              ),
            SafeArea(
              top: false,
              bottom: false,
              child: _buildWideContent(context, song, accent, coverH),
            ),
          ],
        );
      },
    );
  }

  /// Phones get the plain page colour: the cover is whole, so a second blurred
  /// copy behind it only takes away from it.
  Widget _buildPhone(Song song, Color accent, {required bool particles}) {
    return Stack(
      children: [
        const Positioned.fill(child: AmbientLayer()),
        if (particles)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: BeatParticleField(
                  controller: motion,
                  accent: accent,
                  opacity: 0.55,
                ),
              ),
            ),
          ),
        PlayerStage(shell: this, song: song, accent: accent),
      ],
    );
  }

  Widget _buildWideContent(
    BuildContext context,
    Song song,
    Color accent,
    double coverH,
  ) {
    final double topPad = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final double sideWidth = (constraints.maxWidth * 0.4).clamp(
              320.0,
              WideLayout.playerSideWidth * 1.3,
            );
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: sideWidth,
                  child: Column(
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, box) => _FullBleedPlayerPane(
                            song: song,
                            accent: accent,
                            coverKey: coverKey,
                            paneVisible: nowPlayingVisible,
                            audioManager: manager,
                          ),
                        ),
                      ),
                      _buildDock(song, accent),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          PlayerTokens.s6,
                          topPad + PlayerTokens.s3,
                          PlayerTokens.s6,
                          PlayerTokens.s2,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 280),
                            child: PlayerSegmentedPill(
                              labels: <String>[
                                context.l10n.settingsPageLyricsTitle,
                                context.l10n.playerPaneQueue,
                              ],
                              position: landscapePosition,
                              onSelected: selectLandscapeTab,
                              accent: accent,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                                maxWidth: WideLayout.maxContentWidth),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: PlayerTokens.s4,
                              ),
                              child: IndexedStack(
                                index: landscapeTab,
                                children: [
                                  FrozenPane(
                                    moving: paneMoving,
                                    visible: lyricsVisible,
                                    child: LyricsPane(
                                      song: song,
                                      accent: accent,
                                      paneVisible: lyricsVisible,
                                    ),
                                  ),
                                  FrozenPane(
                                    moving: paneMoving,
                                    visible: queueVisible,
                                    child: QueuePane(
                                      accent: accent,
                                      initialShowHistory:
                                          widget.queueShowsHistory,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: _buildFloatingHeader(context, song),
        ),
      ],
    );
  }

  /// Close and menu, floating over the cover and the Lyrics/Queue switch, so
  /// taps between them pass through.
  Widget _buildFloatingHeader(BuildContext context, Song song) {
    return PlayerRouteEntrance(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          WideLayoutGutter.of(context),
          MediaQuery.paddingOf(context).top + PlayerTokens.s1,
          PlayerTokens.s3,
          2,
        ),
        child: PlayerTopBar(
          song: song,
          closeTooltip: context.l10n.playerCloseEsc,
        ),
      ),
    );
  }
}

/// Player page for the full-bleed layout: static cover with a shader fade,
/// then the same info hierarchy and lyric peek as the legacy pane.
class _FullBleedPlayerPane extends ConsumerWidget {
  final Song song;
  final Color accent;
  final GlobalKey coverKey;
  final ValueListenable<bool> paneVisible;
  final AudioPlayerManager audioManager;

  const _FullBleedPlayerPane({
    required this.song,
    required this.accent,
    required this.coverKey,
    required this.paneVisible,
    required this.audioManager,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // With pane swiping on, the cover keeps its track animation but stops
    // claiming horizontal drags, so the pager behind it receives them.
    final swipePanes =
        ref.watch(settingsProvider.select((s) => s.playerSwipeChangesPane));
    // Flex cover: the artwork takes exactly the leftover viewport space, so
    // no slack can pool anywhere - no mid-screen void, no top seam. Falls
    // back to a fixed small cover with scroll on tiny windows and video
    // tracks (whose toggle would overflow the tight column).
    return LayoutBuilder(
      builder: (context, constraints) {
        final double viewportH =
            constraints.maxHeight.isFinite ? constraints.maxHeight : 640;
        if (viewportH < 380 || song.hasVideo) {
          return SingleChildScrollView(
            physics: const MotionScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildCover(context, 240),
                ContentGutter(
                  child: _FullBleedInfoBlock(song: song, accent: accent),
                ),
                _buildLyricPeek(),
                if (song.hasVideo)
                  Center(
                    child: VideoModeToggle(
                      accent: accent,
                      audioManager: audioManager,
                    ),
                  ),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) {
                  // Tall windows: the sharp art stops at a mild crop so it is
                  // never zoomed far, and the space above is filled by a
                  // heavily blurred copy of the same art. The sharp cover's
                  // top edge feathers into it, so the artwork still reads
                  // as reaching the top with no band or seam.
                  final double cap = MediaQuery.sizeOf(context).width * 1.2;
                  final bool capped = c.maxHeight > cap;
                  final double h = capped ? cap : c.maxHeight;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      if (capped)
                        _CoverExtension(song: song, height: c.maxHeight),
                      _CoverPrefetch(
                        audioManager: audioManager,
                        song: song,
                        height: h,
                      ),
                      TrackSwipeSwitcher<Song>(
                        item: song,
                        idOf: (s) => s.filename,
                        audioManager: audioManager,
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
                        builder: (context, s, current) => Align(
                          alignment: Alignment.bottomCenter,
                          child: _buildCover(
                            context,
                            h,
                            fadeTop: capped,
                            forSong: s,
                            current: current,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            ContentGutter(
              child: TrackSwipeSwitcher<Song>(
                item: song,
                idOf: (s) => s.filename,
                audioManager: audioManager,
                travel: 0.35,
                fade: 1,
                builder: (context, s, _) =>
                    _FullBleedInfoBlock(song: s, accent: accent),
              ),
            ),
            _buildLyricPeek(),
          ],
        );
      },
    );
  }

  Widget _buildLyricPeek() => ContentGutter(
        child: SizedBox(
          height: 32,
          child: NowPlayingLyricPeek(
            song: song,
            accent: accent,
            paneVisible: paneVisible,
          ),
        ),
      );

  Widget _buildCover(BuildContext context, double height,
      {bool fadeTop = false, Song? forSong, bool current = true}) {
    final Song song = forSong ?? this.song;
    return ValueListenableBuilder<PlaybackMediaMode>(
      valueListenable: audioManager.effectiveMediaModeNotifier,
      builder: (context, mode, _) {
        final bool isVideo = mode == PlaybackMediaMode.video;
        if (isVideo) {
          if (!current) return SizedBox(height: height);
          return SizedBox(
            width: double.infinity,
            height: height,
            child: PlayerVideoSurface(
              song: song,
              audioManager: audioManager,
              paneVisible: paneVisible,
              frameBuilder: _frameVideo,
            ),
          );
        }
        final bool fadeSide = WideLayout.isWide(context);
        final double width = MediaQuery.sizeOf(context).width;
        return SizedBox(
          width: double.infinity,
          height: height,
          child: PlayerCoverAnchor(
            key: current ? coverKey : null,
            effect: (child, strength) => _SideFade(
              enabled: fadeSide,
              strength: strength,
              child: ShaderMask(
                shaderCallback: (bounds) =>
                    _coverFadeShader(bounds, fadeTop, strength),
                blendMode: BlendMode.dstIn,
                child: ColoredBox(color: Colors.black, child: child),
              ),
            ),
            child: AlbumArtImage(
              url: song.coverUrl ?? '',
              filename: song.filename,
              cacheVersion: song.mtime,
              width: width,
              height: height,
              fadeDuration: Duration.zero,
              filterQuality: FilterQuality.high,
              memCacheWidth:
                  (width * MediaQuery.devicePixelRatioOf(context)).round(),
            ),
          ),
        );
      },
    );
  }

  /// Video fills the cover's box edge to edge, cropping like the artwork does.
  static Widget _frameVideo(Widget child, double? aspectRatio) {
    if (aspectRatio == null) {
      return ColoredBox(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(child: child),
      );
    }
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(width: aspectRatio * 240, height: 240, child: child),
    );
  }

  /// Fades the lower part of the cover (and the top edge when capped) into
  /// the blurred backdrop.
  /// The ramp follows a smoothstep rather than linear segments, so there is no
  /// visible knee where the art starts to dissolve.
  static Shader _coverFadeShader(Rect bounds, bool fadeTop, double strength) {
    Color c(double alpha) => Color.lerp(
          AppTokens.fgPrimary,
          AppTokens.fgPrimary.withValues(alpha: alpha),
          strength,
        )!;
    final colors = <Color>[];
    final stops = <double>[];
    if (fadeTop) {
      for (var i = 0; i <= 4; i++) {
        final double t = i / 4;
        colors.add(c(Curves.easeInOut.transform(t)));
        stops.add(0.24 * t);
      }
    } else {
      colors.add(AppTokens.fgPrimary);
      stops.add(0.0);
    }
    const double fadeStart = 0.5;
    for (var i = 0; i <= 8; i++) {
      final double t = i / 8;
      final double smooth = t * t * (3 - 2 * t);
      colors.add(c(1 - smooth));
      stops.add(fadeStart + (1 - fadeStart) * t);
    }
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
      stops: stops,
    ).createShader(bounds);
  }
}

/// Dissolves the right edge of the cover into the backdrop on wide windows,
/// where the cover column sits beside the lyrics instead of spanning the screen.
class _SideFade extends StatelessWidget {
  final bool enabled;
  final double strength;
  final Widget child;

  const _SideFade({
    required this.enabled,
    required this.strength,
    required this.child,
  });

  static double _smootherstep(double t) => t * t * t * (t * (t * 6 - 15) + 10);

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => LinearGradient(
        colors: <Color>[
          for (var i = 0; i <= 12; i++)
            AppTokens.fgPrimary
                .withValues(alpha: 1 - strength * _smootherstep(i / 12)),
        ],
        stops: <double>[
          for (var i = 0; i <= 12; i++) 0.3 + 0.7 * (i / 12),
        ],
      ).createShader(bounds),
      child: child,
    );
  }
}

/// Blurred, full-height copy of the cover that fills the area above a capped
/// sharp cover on tall windows. Static, so it is cached behind a repaint
/// boundary and crossfades on track change.
class _CoverExtension extends StatelessWidget {
  final Song song;
  final double height;

  const _CoverExtension({required this.song, required this.height});

  @override
  Widget build(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    return IgnorePointer(
      child: RepaintBoundary(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              for (var i = 0; i <= 6; i++)
                AppTokens.fgPrimary.withValues(
                  alpha: 1 - Curves.easeIn.transform(i / 6),
                ),
            ],
            stops: const <double>[0.0, 0.2, 0.35, 0.5, 0.62, 0.72, 0.8],
          ).createShader(bounds),
          child: AnimatedSwitcher(
            duration: PlayerTokens.dSlow,
            switchInCurve: PlayerTokens.cStandard,
            child: ClipRect(
              key: ValueKey(song.filename),
              child: BlurredCoverRaster(
                url: song.coverUrl ?? '',
                cacheVersion: song.mtime,
                sigma: 28,
                width: math.max(width, height),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Decodes the neighbouring tracks' covers off-screen at the exact size the
/// player draws them, so a skip slides in a ready image instead of fading
/// one in after the slide.
class _CoverPrefetch extends StatelessWidget {
  final AudioPlayerManager audioManager;
  final Song song;
  final double height;

  const _CoverPrefetch({
    required this.audioManager,
    required this.song,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final queue = audioManager.queueNotifier.value;
    final int i = queue.indexWhere((q) => q.song.filename == song.filename);
    if (i < 0) return const SizedBox.shrink();
    final double w = MediaQuery.sizeOf(context).width;
    final int memW = (w * MediaQuery.devicePixelRatioOf(context)).round();
    return Offstage(
      child: Column(
        children: [
          for (final int j in <int>[i - 1, i + 1])
            if (j >= 0 && j < queue.length)
              AlbumArtImage(
                url: queue[j].song.coverUrl ?? '',
                filename: queue[j].song.filename,
                cacheVersion: queue[j].song.mtime,
                width: w,
                height: height,
                memCacheWidth: memW,
                fit: BoxFit.cover,
              ),
        ],
      ),
    );
  }
}

class _FullBleedInfoBlock extends ConsumerWidget {
  final Song song;
  final Color accent;

  const _FullBleedInfoBlock({required this.song, required this.accent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextStyle subtitle =
        PlayerTokens.trackSubtitle(context).copyWith(fontSize: 16);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShrinkThenWrapText(
                song.title,
                maxLines: 2,
                minFontSize: 22,
                style: PlayerTokens.nowPlayingTitle(context),
              ),
              const SizedBox(height: PlayerTokens.s1),
              Row(
                children: [
                  Flexible(
                    child: ClickableArtistText(
                      artist: song.artist,
                      style: subtitle,
                      onArtistTap: (artistName) => songActionGoToArtistByName(
                        context,
                        ref,
                        artistName,
                        remote: song.isRemote,
                      ),
                    ),
                  ),
                  if (song.album.isNotEmpty) ...[
                    Text(', ', style: subtitle),
                    Flexible(
                      child: Pressable(
                        alignment: Alignment.centerLeft,
                        onTap: () => songActionGoToAlbum(context, ref, song),
                        child: Text(
                          song.album,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: subtitle,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: PlayerTokens.s3),
        // The 48pt hit box leaves the 28pt heart inset by 10pt; pull it back
        // so the icon's edge lines up with the seek bar. Hit-testing follows
        // the transform.
        Transform.translate(
          offset: const Offset(10, 0),
          child: FavoriteHeartButton(
            filename: song.filename,
            title: song.title,
            song: song,
            accent: accent,
            inactiveColor:
                AppTokens.fgPrimary.withValues(alpha: PlayerTokens.aSecondary),
          ),
        ),
      ],
    );
  }
}
