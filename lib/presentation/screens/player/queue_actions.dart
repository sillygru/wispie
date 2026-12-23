import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/providers.dart';
import '../../components/app_dialog.dart';
import '../../components/app_feedback.dart';
import '../../components/app_text_action.dart';
import '../../components/transport_controls.dart';
import '../../tokens/app_icons.dart';
import '../../tokens/player_tokens.dart';

/// Bottom of the queue page: what can be done with the queue as a whole.
class QueueActions extends ConsumerWidget {
  final Color accent;

  const QueueActions({super.key, required this.accent});

  Future<void> _saveAsPlaylist(BuildContext context, WidgetRef ref) async {
    final audioManager = ref.read(audioPlayerManagerProvider);
    final name = await showAppTextPrompt(
      context,
      title: context.l10n.playlistNameHint,
    );
    if (name == null || name.trim().isEmpty || !context.mounted) return;

    final int current = audioManager.player.currentIndex ?? 0;
    final songs = [
      for (final item in audioManager.queueNotifier.value.skip(current))
        item.song,
    ];
    if (songs.isEmpty) return;
    final notifier = ref.read(userDataProvider.notifier);
    for (final song in songs.where((song) => song.isRemote)) {
      await notifier.cacheRemoteSong(song);
    }
    await notifier.createPlaylist(name.trim(), songs.first.filename);
    await notifier.bulkAddSongsToPlaylist(
      ref.read(userDataProvider).playlists.first.id,
      [for (final song in songs.skip(1)) song.filename],
    );
    if (!context.mounted) return;
    appSnack(
      context,
      context.l10n.playlistCreated(name.trim()),
      tone: AppTone.success,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final player = audioManager.player;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        PlayerTokens.gutter,
        PlayerTokens.s1,
        PlayerTokens.gutter,
        PlayerTokens.s2 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          AppTextAction(
            icon: AppIcons.shuffle,
            label: context.l10n.songListShuffle,
            onTap: audioManager.shuffleUpcoming,
          ),
          StreamBuilder<LoopMode>(
            stream: player.loopModeStream,
            initialData: player.loopMode,
            builder: (context, snapshot) {
              final LoopMode mode = snapshot.data ?? LoopMode.off;
              return AppTextAction(
                icon:
                    mode == LoopMode.one ? AppIcons.repeatOne : AppIcons.repeat,
                label: context.l10n.playerRepeat,
                active: mode != LoopMode.off,
                accent: accent,
                onTap: () => player.setLoopMode(mode.next),
              );
            },
          ),
          Flexible(
            child: AppTextAction(
              icon: AppIcons.playlistAdd,
              label: context.l10n.queueSaveAsPlaylist,
              onTap: () => _saveAsPlaylist(context, ref),
            ),
          ),
        ],
      ),
    );
  }
}
