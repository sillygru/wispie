import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../models/queue_item.dart';
import '../../../providers/providers.dart';
import '../../components/pressable.dart';
import '../../tokens/app_tokens.dart';
import '../../tokens/player_tokens.dart';
import '../../widgets/now_playing_lyric_peek.dart';
import 'player_shell_state.dart';
import '../../../models/song.dart';

/// Under the cover page's controls: one card into the lyrics and one into the
/// queue, each showing what is waiting there.
class PlayerPageLinks extends ConsumerWidget {
  final PlayerShellState shell;
  final Song song;
  final Color accent;

  const PlayerPageLinks({
    super.key,
    required this.shell,
    required this.song,
    required this.accent,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(audioPlayerManagerProvider);
    final TextStyle line = PlayerTokens.trackTitle(context);
    Widget text(String value) => Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: line,
        );

    return Row(
      children: [
        Expanded(
          child: _LinkCard(
            label: context.l10n.settingsPageLyricsTitle,
            icon: Icons.lyrics_outlined,
            tooltip: context.l10n.playerOpenLyrics,
            onTap: () => shell.goToPane(PlayerPane.lyrics.index),
            child: NowPlayingLyricPeek(
              song: song,
              accent: accent,
              paneVisible: shell.nowPlayingVisible,
              style: line,
              placeholder: text(context.l10n.playerOpenLyrics),
            ),
          ),
        ),
        const SizedBox(width: PlayerTokens.s3),
        Expanded(
          child: _LinkCard(
            label: context.l10n.queueTabUpNext,
            icon: Icons.queue_music_rounded,
            tooltip: context.l10n.playerOpenQueue,
            onTap: () => shell.goToPane(PlayerPane.queue.index),
            child: ValueListenableBuilder<List<QueueItem>>(
              valueListenable: manager.queueNotifier,
              builder: (context, queue, _) => StreamBuilder<int?>(
                stream: manager.settledCurrentIndexStream,
                initialData: manager.player.currentIndex,
                builder: (context, snapshot) {
                  final int next = (snapshot.data ?? -1) + 1;
                  return text(
                    next < queue.length
                        ? queue[next].song.title
                        : context.l10n.playerOpenQueue,
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LinkCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  const _LinkCard({
    required this.label,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  static const double _lineHeight = 24;

  @override
  Widget build(BuildContext context) {
    final Color quiet = Colors.white.withValues(alpha: PlayerTokens.aSecondary);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        child: Pressable(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: PlayerTokens.s3,
              vertical: PlayerTokens.s2,
            ),
            decoration: BoxDecoration(
              color: AppTokens.surface(2),
              borderRadius: PlayerTokens.brMd,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 16, color: quiet),
                    const SizedBox(width: PlayerTokens.s2),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PlayerTokens.meta(context).copyWith(
                          color: quiet,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                // The lyric line scrolls itself; its taps belong to the card.
                IgnorePointer(
                  child: SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(_lineHeight),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: child,
                    ),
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
