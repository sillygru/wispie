import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../tokens/player_tokens.dart';

/// Top of the lyrics and queue pages: what is playing, and the way back to the
/// cover.
class PlayerPageHeader extends StatelessWidget {
  final Song song;
  final VoidCallback onBack;

  /// Control drawn before the back arrow.
  final Widget? action;

  const PlayerPageHeader({
    super.key,
    required this.song,
    required this.onBack,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        PlayerTokens.gutter,
        PlayerTokens.s2,
        PlayerTokens.s2,
        PlayerTokens.s1,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PlayerTokens.paneTitle(context),
                ),
                const SizedBox(height: 2),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PlayerTokens.trackSubtitle(context),
                ),
              ],
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: PlayerTokens.s3),
            action!,
          ],
          IconButton(
            tooltip: context.l10n.playerBackToPlayer,
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
            onPressed: onBack,
          ),
        ],
      ),
    );
  }
}
