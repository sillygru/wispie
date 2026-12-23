import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../cover_gradient/glass_chrome.dart';
import '../player_panel/player_panel.dart';
import '../tokens/player_tokens.dart';
import '../widgets/album_art_image.dart';
import '../widgets/song_options_menu.dart';
import 'pressable.dart';

/// Top of the lyrics and queue pages: the way back to the cover, what is
/// playing, and the song's menu.
class PlayerPageHeader extends ConsumerWidget {
  final Song song;
  final VoidCallback onBack;

  const PlayerPageHeader({
    super.key,
    required this.song,
    required this.onBack,
  });

  static const double _coverSize = 44;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        PlayerTokens.s1,
        PlayerTokens.s2,
        PlayerTokens.s2,
        PlayerTokens.s1,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: context.l10n.playerBackToPlayer,
            icon: const Icon(Icons.arrow_back_rounded),
            color: Colors.white,
            onPressed: onBack,
          ),
          Expanded(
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
          IconButton(
            tooltip: context.l10n.playerSongOptions,
            icon: const Icon(Icons.more_vert_rounded),
            color: Colors.white,
            onPressed: () => showSongOptionsMenu(
              context,
              ref,
              song.filename,
              song.title,
              song: song,
            ),
          ),
        ],
      ),
    );
  }
}

/// Top of the cover page: close on one side, the song's menu on the other.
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
          onPressed: () => showSongOptionsMenu(
            context,
            ref,
            song.filename,
            song.title,
            song: song,
          ),
        ),
      ],
    );
  }
}
