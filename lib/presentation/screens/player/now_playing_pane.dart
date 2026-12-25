import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/song.dart';
import '../../../providers/providers.dart';
import '../../../providers/settings_provider.dart';
import '../../components/favorite_heart_button.dart';
import '../../components/pressable.dart';
import '../../components/song_actions.dart';
import '../../tokens/player_tokens.dart';
import '../../widgets/clickable_artist_text.dart';
import '../../widgets/now_playing_lyric_peek.dart';
import '../../widgets/player_motion.dart';
import '../../widgets/shrink_then_wrap_text.dart';
import 'cover_stage.dart';
import 'video_surface.dart';
import '../../tokens/app_tokens.dart';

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

  const NowPlayingPane({
    super.key,
    required this.song,
    required this.accent,
    required this.motion,
    required this.coverKey,
    required this.paneVisible,
  });

  @override
  ConsumerState<NowPlayingPane> createState() => _NowPlayingPaneState();
}

class _NowPlayingPaneState extends ConsumerState<NowPlayingPane>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  static const double _gutter = PlayerTokens.s5;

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
        final coverCap = constraints.maxHeight * PlayerTokens.coverMaxFraction;

        return Column(
          children: [
            const SizedBox(height: PlayerTokens.s4),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: _gutter),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final side = math
                        .min(box.maxWidth, box.maxHeight)
                        .clamp(0.0, coverCap);

                    return PlayerCoverStage(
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _gutter),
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

  Widget _buildTitleBlock(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _gutter),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShrinkThenWrapText(
                  widget.song.title,
                  maxLines: 2,
                  minFontSize: 16,
                  style: PlayerTokens.paneTitle(context).copyWith(fontSize: 22),
                ),
                const SizedBox(height: PlayerTokens.s1),
                ClickableArtistText(
                  artist: widget.song.artist,
                  style: PlayerTokens.trackSubtitle(context)
                      .copyWith(fontSize: 14),
                  onArtistTap: (artistName) => songActionGoToArtistByName(
                    context,
                    ref,
                    artistName,
                    remote: widget.song.isRemote,
                  ),
                ),
                if (widget.song.album.isNotEmpty) ...[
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
                AppTokens.fgPrimary.withValues(alpha: PlayerTokens.aSecondary),
          ),
        ],
      ),
    );
  }
}
