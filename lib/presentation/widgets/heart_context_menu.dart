import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/l10n.dart';
import '../../providers/providers.dart';
import '../../models/playlist.dart';
import '../../models/song.dart';
import 'playlist_selector_dialog.dart';
import '../components/app_feedback.dart';
import '../components/app_sheet.dart';
import '../components/song_actions.dart';
import '../tokens/app_icons.dart';

void showHeartContextMenu({
  required BuildContext context,
  required WidgetRef ref,
  required String songFilename,
  required String songTitle,
  Song? song,
}) {
  showAppSheet<void>(
    context,
    title: songTitle,
    builder: (sheetContext) => Consumer(
      builder: (_, sheetRef, __) {
        final l10n = context.l10n;
        final userData = sheetRef.watch(userDataProvider);
        final isFavorite = userData.isFavorite(songFilename);
        final isSuggestLess = userData.isSuggestLess(songFilename);
        final latest = _latestPlaylistWith(userData.playlists, songFilename);

        void run(VoidCallback action) {
          Navigator.pop(sheetContext);
          action();
        }

        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSheetAction(
                icon: AppIcons.favorite,
                label: isFavorite
                    ? l10n.songMenuRemoveFavorite
                    : l10n.songMenuAddFavorite,
                onTap: () => run(() => ref
                    .read(userDataProvider.notifier)
                    .toggleFavorite(songFilename, remoteSong: song)),
              ),
              AppSheetAction(
                icon: AppIcons.playlistAdd,
                label: l10n.songMenuAddToPlaylist,
                onTap: () => run(() =>
                    _handleAddToPlaylist(context, ref, songFilename, song)),
              ),
              AppSheetAction(
                icon: AppIcons.add,
                label: l10n.songMenuAddToNewPlaylist,
                onTap: () => run(() => songActionAddToNewPlaylist(
                    context, ref, songFilename,
                    song: song)),
              ),
              AppSheetAction(
                icon: AppIcons.heartBroken,
                label: isSuggestLess
                    ? l10n.songMenuSuggestMore
                    : l10n.songMenuSuggestLess,
                onTap: () => run(() => ref
                    .read(userDataProvider.notifier)
                    .toggleSuggestLess(songFilename)),
              ),
              if (latest != null)
                AppSheetAction(
                  icon: AppIcons.playlistRemove,
                  label: l10n.heartMenuRemoveFromPlaylist(latest.name),
                  isDanger: true,
                  onTap: () => run(() => _handleRemoveFromPlaylist(
                      context, ref, songFilename, latest)),
                ),
            ],
          ),
        );
      },
    ),
  );
}

/// The playlist the song was added to most recently.
Playlist? _latestPlaylistWith(List<Playlist> playlists, String filename) {
  Playlist? latest;
  double latestAddedAt = -1;
  for (final playlist in playlists.where((p) => !p.isRecommendation)) {
    for (final entry in playlist.songs) {
      if (entry.songFilename == filename && entry.addedAt > latestAddedAt) {
        latestAddedAt = entry.addedAt;
        latest = playlist;
      }
    }
  }
  return latest;
}

void _handleAddToPlaylist(
  BuildContext context,
  WidgetRef ref,
  String songFilename,
  Song? song,
) {
  if (song?.isRemote == true) {
    ref.read(userDataProvider.notifier).cacheRemoteSong(song!);
  }
  final playlists = ref
      .read(userDataProvider)
      .playlists
      .where((p) => !p.isRecommendation)
      .toList();
  final sorted = List.of(playlists)
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  if (sorted.isEmpty) {
    showPlaylistSelector(context, ref, songFilename);
  } else {
    final latest = sorted.first;
    // If already in latest, show picker immediately
    if (latest.songs.any((s) => s.songFilename == songFilename)) {
      showPlaylistSelector(context, ref, songFilename);
    } else {
      ref
          .read(userDataProvider.notifier)
          .addSongToPlaylist(latest.id, songFilename, remoteSong: song);
      appSnack(
        context,
        context.l10n.songAddedToPlaylist(latest.name),
        actionLabel: context.l10n.actionChange,
        // "Change" offers the full picker rather than moving it again: the song
        // may belong in several playlists.
        onAction: () => showPlaylistSelector(context, ref, songFilename),
      );
    }
  }
}

void _handleRemoveFromPlaylist(BuildContext context, WidgetRef ref,
    String songFilename, Playlist playlist) {
  ref
      .read(userDataProvider.notifier)
      .removeSongFromPlaylist(playlist.id, songFilename);
  appSnack(
    context,
    context.l10n.heartMenuRemovedFromPlaylist(playlist.name),
    actionLabel: context.l10n.actionChange,
    onAction: () => showPlaylistSelector(context, ref, songFilename),
  );
}
