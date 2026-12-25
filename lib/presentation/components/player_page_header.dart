import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../cover_gradient/glass_chrome.dart';
import '../player_panel/player_panel.dart';
import '../tokens/player_tokens.dart';
import '../widgets/song_options_menu.dart';
import 'pressable.dart';
import 'song_actions.dart';
import '../tokens/app_tokens.dart';
import 'app_icon.dart';
import '../tokens/app_icons.dart';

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
            icon: const AppIcon(AppIcons.arrowDown, size: 30),
            color: AppTokens.fgPrimary,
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
            icon: const AppIcon(AppIcons.more, size: 26),
            color: AppTokens.fgPrimary,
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
          icon: const AppIcon(AppIcons.arrowDown),
          tooltip: closeTooltip,
          onPressed: PlayerPanel.close,
        ),
        const Spacer(),
        GlassCircleButton(
          icon: const AppIcon(AppIcons.more),
          tooltip: context.l10n.playerSongOptions,
          onPressed: () => _showSongMenu(context, ref, song),
        ),
      ],
    );
  }
}
