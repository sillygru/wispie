import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../cover_gradient/glass_chrome.dart';
import '../player_panel/player_panel.dart';
import '../tokens/player_tokens.dart';
import '../widgets/album_art_image.dart';
import '../widgets/song_options_menu.dart';
import 'pressable.dart';
import 'song_actions.dart';
import 'transport_controls.dart';

/// Top of the lyrics and of the open queue: what is playing, pause, and the way
/// back to the cover.
class PlayerPageHeader extends ConsumerWidget {
  final Song song;
  final VoidCallback onBack;

  const PlayerPageHeader({
    super.key,
    required this.song,
    required this.onBack,
  });

  static const double _coverSize = 58;
  static const double height = _coverSize + PlayerTokens.s2 * 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(audioPlayerManagerProvider);
    final l10n = context.l10n;
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.only(
          left: PlayerTokens.gutter,
          right: PlayerTokens.s2,
        ),
        child: Row(
          children: [
            Expanded(
              child: Tooltip(
                message: l10n.playerBackToPlayer,
                child: Pressable(
                  onTap: onBack,
                  child: Row(
                    children: [
                      AlbumArtImage(
                        url: song.coverUrl ?? '',
                        filename: song.filename,
                        cacheVersion: song.mtime,
                        width: _coverSize,
                        height: _coverSize,
                        borderRadius: PlayerTokens.rSm,
                      ),
                      const SizedBox(width: PlayerTokens.s3),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PlayerTokens.trackTitle(context),
                            ),
                            Text(
                              song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PlayerTokens.trackSubtitle(context),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: manager.playingNotifier,
              builder: (context, playing, _) => IconButton(
                tooltip: playing ? l10n.songListPause : l10n.songListPlay,
                icon: PlayPauseMorphIcon(
                  playing: playing,
                  size: 28,
                  color: Colors.white,
                ),
                onPressed: manager.togglePlayPause,
              ),
            ),
            IconButton(
              tooltip: l10n.playerBackToPlayer,
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 28),
              color: Colors.white,
              onPressed: onBack,
            ),
          ],
        ),
      ),
    );
  }
}

void _showSongMenu(BuildContext context, WidgetRef ref, Song song) =>
    showSongOptionsMenu(context, ref, song.filename, song.title, song: song);

/// Top of the phone cover page: close, the album, and the song's menu.
class PlayerCoverTopBar extends ConsumerWidget {
  final Song song;

  const PlayerCoverTopBar({super.key, required this.song});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PlayerTokens.s2),
      child: Row(
        children: [
          IconButton(
            tooltip: context.l10n.actionClose,
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
            color: Colors.white,
            onPressed: PlayerPanel.close,
          ),
          Expanded(
            child: Pressable(
              onTap: song.album.trim().isEmpty
                  ? null
                  : () => songActionGoToAlbum(context, ref, song),
              child: Text(
                song.album,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: PlayerTokens.sectionLabel(context),
              ),
            ),
          ),
          IconButton(
            tooltip: context.l10n.playerSongOptions,
            icon: const Icon(Icons.more_horiz_rounded, size: 26),
            color: Colors.white,
            onPressed: () => _showSongMenu(context, ref, song),
          ),
        ],
      ),
    );
  }
}

/// The same two buttons over the wide full-bleed cover, on glass.
class PlayerTopBar extends ConsumerWidget {
  final Song song;
  final String closeTooltip;

  const PlayerTopBar({
    super.key,
    required this.song,
    required this.closeTooltip,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      children: [
        GlassCircleButton(
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          tooltip: closeTooltip,
          onPressed: PlayerPanel.close,
        ),
        const Spacer(),
        GlassCircleButton(
          icon: const Icon(Icons.more_vert_rounded),
          tooltip: context.l10n.playerSongOptions,
          onPressed: () => _showSongMenu(context, ref, song),
        ),
      ],
    );
  }
}
