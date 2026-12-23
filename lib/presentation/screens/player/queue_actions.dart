import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/providers.dart';
import '../../components/app_dialog.dart';
import '../../components/app_feedback.dart';

/// Asks for a name and saves the current song and everything after it as a new
/// playlist.
Future<void> saveQueueAsPlaylist(BuildContext context, WidgetRef ref) async {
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

/// Empties everything after the current song, once confirmed.
Future<void> confirmClearUpcoming(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final confirmed = await showAppConfirm(
    context,
    title: l10n.queueClearDialogTitle,
    message: l10n.queueClearDialogMessage,
    confirmLabel: l10n.queueClearAll,
    isDanger: true,
  );
  if (confirmed != true || !context.mounted) return;
  ref.read(audioPlayerManagerProvider).clearUpcoming();
}
