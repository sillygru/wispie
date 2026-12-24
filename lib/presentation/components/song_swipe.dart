import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../models/song_swipe_action.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_palette.dart';
import '../widgets/playlist_selector_dialog.dart';
import 'song_actions.dart';
import 'swipe_band.dart';

extension SongSwipeActionLabels on SongSwipeAction {
  /// For settings.
  String title(AppLocalizations l10n) => switch (this) {
        SongSwipeAction.playNext => l10n.songMenuPlayNext,
        SongSwipeAction.addToQueue => l10n.songMenuAddToQueue,
        SongSwipeAction.toggleFavorite => l10n.bulkFavorite,
        SongSwipeAction.addToPlaylist => l10n.songMenuAddToPlaylist,
        SongSwipeAction.menu => l10n.songSwipeMenuTitle,
        SongSwipeAction.none => l10n.setupOff,
      };

  /// What pulling [song] aside uncovers, or null when that side is off.
  SwipeBandAction? bandAction(
    BuildContext context,
    WidgetRef ref,
    Song song, {
    required Color accent,
    required VoidCallback openMenu,
  }) {
    final l10n = context.l10n;
    final AppPalette palette = context.palette;
    SwipeBandAction act(AppIconData icon, String label, VoidCallback run) =>
        SwipeBandAction(
          icon: icon,
          label: label,
          color: accent,
          foreground: palette.onInk,
          onCommit: run,
        );
    return switch (this) {
      SongSwipeAction.playNext => act(
          AppIcons.queuePlayNext,
          l10n.songMenuPlayNext,
          () => unawaited(songActionPlayNext(context, ref, song)),
        ),
      SongSwipeAction.addToQueue => act(
          AppIcons.queue,
          l10n.playerPaneQueue,
          () => unawaited(songActionAddToQueue(context, ref, song)),
        ),
      SongSwipeAction.toggleFavorite => act(
          AppIcons.favorite,
          l10n.bulkFavorite,
          () => songActionToggleFavorite(
            context,
            ref,
            song.filename,
            song.title,
            song: song,
          ),
        ),
      SongSwipeAction.addToPlaylist => act(
          AppIcons.playlistAdd,
          l10n.songSwipePlaylist,
          () => showPlaylistSelector(context, ref, song.filename),
        ),
      SongSwipeAction.menu => SwipeBandAction(
          icon: AppIcons.more,
          label: l10n.songSwipeMenu,
          color: palette.panel,
          foreground: palette.ink,
          onCommit: openMenu,
        ),
      SongSwipeAction.none => null,
    };
  }
}
