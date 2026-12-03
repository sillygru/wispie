import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../../models/quick_action_config.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../providers/selection_provider.dart';
import '../screens/edit_metadata_screen.dart';
import 'playlist_selector_dialog.dart';
import 'folder_picker.dart';
import '../tokens/app_tokens.dart';
import '../components/app_dialog.dart';
import '../components/app_feedback.dart';
import '../components/pressable.dart';
import '../components/song_share.dart';
import '../routes/app_page_route.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';

class BulkSelectionBar extends ConsumerWidget {
  const BulkSelectionBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectionState = ref.watch(selectionProvider);
    if (!selectionState.isSelectionMode) return const SizedBox.shrink();

    final accent = AppTokens.accentOf(context, ref);
    final settings = ref.watch(settingsProvider);
    final enabledActions = settings.quickActionConfig.enabledActions;
    final actionOrder = settings.quickActionConfig.actionOrder;

    final selectedCount = selectionState.selectedFilenames.length;
    final byFilename = ref.watch(songsByFilenameProvider);
    final selectedSongs = <Song>[];
    var hasRemoteSong = false;
    for (final filename in selectionState.selectedFilenames) {
      final song = byFilename[filename];
      if (song == null) continue;
      selectedSongs.add(song);
      hasRemoteSong = hasRemoteSong || song.isRemote;
    }
    // Anything without a file behind it can only take the catalogue actions.
    final fileOnly = selectedCount != selectedSongs.length || hasRemoteSong;

    final currentSong =
        ref.read(audioPlayerManagerProvider).currentSongNotifier.value;
    final isCurrentlyPlaying = currentSong != null &&
        byFilename.containsKey(currentSong.filename) &&
        selectionState.selectedFilenames.contains(currentSong.filename);

    final buttons = <Widget>[];
    for (final action in actionOrder) {
      if (!enabledActions.contains(action)) continue;

      Widget? button;
      switch (action) {
        case QuickAction.toggleFavorite:
          button =
              _buildFavoriteButton(context, ref, selectedSongs, selectedCount);
          break;
        case QuickAction.addToPlaylist:
          button =
              _buildPlaylistButton(context, ref, selectedSongs, selectedCount);
          break;
        case QuickAction.share:
          button = _buildShareButton(context, ref, selectedSongs, selectedCount,
              fileOnly: fileOnly);
          break;
        case QuickAction.editMetadata:
          button = _buildMetadataButton(
              context, ref, selectedSongs, selectedCount, isCurrentlyPlaying,
              fileOnly: fileOnly);
          break;
        case QuickAction.hide:
          button = _buildHideButton(context, ref, selectedSongs, selectedCount);
          break;
        case QuickAction.delete:
          button = _buildDeleteButton(
              context, ref, selectedSongs, selectedCount,
              fileOnly: fileOnly);
          break;
        case QuickAction.playNext:
          button =
              _buildPlayNextButton(context, ref, selectedSongs, selectedCount);
          break;
        case QuickAction.moveToFolder:
          button = _buildMoveToFolderButton(
              context, ref, selectedSongs, selectedCount,
              fileOnly: fileOnly);
          break;
        case QuickAction.toggleSuggestLess:
          button = _buildSuggestLessButton(
              context, ref, selectedSongs, selectedCount);
          break;
        case QuickAction.addToNewPlaylist:
          button = _buildAddToNewPlaylistButton(
              context, ref, selectedSongs, selectedCount);
          break;
        case QuickAction.goToAlbum:
        case QuickAction.goToArtist:
          break;
      }
      if (button != null) buttons.add(button);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          AppTokens.surface(2),
          Theme.of(context).scaffoldBackgroundColor,
        ),
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTokens.rLg),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const AppIcon(AppIcons.close),
                  tooltip: AppLocalizations.of(context).actionDone,
                  onPressed: () =>
                      ref.read(selectionProvider.notifier).exitSelectionMode(),
                ),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: '$selectedCount',
                      style: AppTokens.paneTitle(context).copyWith(
                        color: accent,
                        fontSize: 18,
                      ),
                    ),
                    TextSpan(
                      text: ' ${AppLocalizations.of(context).bulkSelected}',
                      style:
                          AppTokens.paneTitle(context).copyWith(fontSize: 18),
                    ),
                  ]),
                ),
                const Spacer(),
                // Select all means the library, which a streamed selection is not.
                if (!fileOnly)
                  TextButton(
                    onPressed: () {
                      final allFilenames = (ref.read(songsProvider).value ?? [])
                          .map((song) => song.filename)
                          .toList();
                      ref
                          .read(selectionProvider.notifier)
                          .selectAll(allFilenames);
                    },
                    style: TextButton.styleFrom(foregroundColor: accent),
                    child: Text(AppLocalizations.of(context).bulkSelectAll),
                  ),
              ],
            ),
            const SizedBox(height: AppTokens.s2),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: buttons,
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _buildFavoriteButton(
      BuildContext context, WidgetRef ref, List<Song> songs, int count) {
    final l10n = AppLocalizations.of(context);
    final userData = ref.read(userDataProvider);
    final allFavorited = songs.every((s) => userData.isFavorite(s.filename));

    return _ActionButton(
      icon: allFavorited ? AppIcons.favorite : AppIcons.favorite,
      label: allFavorited ? l10n.bulkUnfavorite : l10n.bulkFavorite,
      color: allFavorited ? AppTokens.danger : null,
      onTap: () {
        if (!context.mounted) return;
        final filenames = songs.map((s) => s.filename).toList();
        ref
            .read(userDataProvider.notifier)
            .bulkToggleFavorite(filenames, !allFavorited);
        ref.read(selectionProvider.notifier).exitSelectionMode();
        if (!context.mounted) return;
        appSnack(
            context,
            allFavorited
                ? l10n.bulkRemovedFromFavorites(songs.length)
                : l10n.bulkAddedToFavorites(songs.length));
      },
    );
  }

  Widget _buildPlaylistButton(
      BuildContext context, WidgetRef ref, List<Song> songs, int count) {
    return _ActionButton(
      icon: AppIcons.playlistAdd,
      label: AppLocalizations.of(context).bulkPlaylist,
      onTap: () {
        if (!context.mounted) return;
        final filenames = songs.map((s) => s.filename).toList();
        final playlists = ref
            .read(userDataProvider)
            .playlists
            .where((p) => !p.isRecommendation)
            .toList();
        final sorted = List.of(playlists)
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

        if (sorted.isEmpty) {
          showBulkPlaylistSelector(context, ref, filenames);
        } else {
          final latest = sorted.first;
          ref
              .read(userDataProvider.notifier)
              .bulkAddSongsToPlaylist(latest.id, filenames);
          ref.read(selectionProvider.notifier).exitSelectionMode();
          if (!context.mounted) return;

          appSnack(
            context,
            AppLocalizations.of(context)
                .bulkAddedToPlaylist(songs.length, latest.name),
            actionLabel: AppLocalizations.of(context).actionChange,
            onAction: () => showBulkPlaylistSelector(context, ref, filenames),
          );
        }
      },
    );
  }

  Widget _buildShareButton(
      BuildContext context, WidgetRef ref, List<Song> songs, int count,
      {bool fileOnly = false}) {
    return _ActionButton(
      icon: AppIcons.share,
      label: AppLocalizations.of(context).songMenuShare,
      onTap: fileOnly
          ? null
          : () async {
              final selection = ref.read(selectionProvider.notifier);
              if (await shareLocalSongs(context, songs) && context.mounted) {
                selection.exitSelectionMode();
              }
            },
    );
  }

  Widget _buildMetadataButton(BuildContext context, WidgetRef ref,
      List<Song> songs, int count, bool isCurrentlyPlaying,
      {bool fileOnly = false}) {
    return _ActionButton(
      icon: AppIcons.edit,
      label: AppLocalizations.of(context).bulkMetadata,
      onTap: fileOnly || isCurrentlyPlaying || count != 1
          ? null
          : () {
              context.pushApp(EditMetadataScreen(song: songs[0]));
            },
    );
  }

  Widget _buildHideButton(
      BuildContext context, WidgetRef ref, List<Song> songs, int count) {
    return _ActionButton(
      icon: AppIcons.visibilityOff,
      label: AppLocalizations.of(context).actionHide,
      onTap: () async {
        final l10n = AppLocalizations.of(context);
        final confirmed = await showAppConfirm(
          context,
          title: l10n.bulkHideTitle,
          message: l10n.bulkHideMessage(songs.length),
          confirmLabel: l10n.actionHide,
          isDanger: true,
        );
        if (confirmed == true) {
          ref.read(userDataProvider.notifier).bulkHide(
                songs.map((s) => s.filename).toList(),
                true,
              );
          ref.read(selectionProvider.notifier).exitSelectionMode();
        }
      },
    );
  }

  Widget _buildDeleteButton(
      BuildContext context, WidgetRef ref, List<Song> songs, int count,
      {bool fileOnly = false}) {
    return _ActionButton(
      icon: AppIcons.delete,
      label: AppLocalizations.of(context).actionDelete,
      color: AppTokens.danger,
      onTap: fileOnly
          ? null
          : () async {
              final l10n = AppLocalizations.of(context);
              final choice = await _showBulkDeleteChoice(context, songs.length);
              if (choice == null) return;

              if (choice == _BulkDeleteChoice.removeFromLibrary) {
                ref.read(userDataProvider.notifier).bulkHide(
                      songs.map((s) => s.filename).toList(),
                      true,
                    );
                ref.read(selectionProvider.notifier).exitSelectionMode();
                if (!context.mounted) return;
                appSnack(context, l10n.bulkRemovedFromLibrary(songs.length));
                return;
              }

              ref.read(songsProvider.notifier).bulkDeleteSongs(songs);
              ref.read(selectionProvider.notifier).exitSelectionMode();
            },
    );
  }

  Widget _buildPlayNextButton(
      BuildContext context, WidgetRef ref, List<Song> songs, int count) {
    return _ActionButton(
      icon: AppIcons.queue,
      label: AppLocalizations.of(context).songMenuPlayNext,
      onTap: () {
        if (!context.mounted) return;
        final orderedFilenames =
            ref.read(selectionProvider.notifier).getOrderedSelection();
        final audioManager = ref.read(audioPlayerManagerProvider);

        for (final filename in orderedFilenames) {
          final index = songs.indexWhere((s) => s.filename == filename);
          if (index < 0) continue;
          audioManager.playNext(songs[index]);
        }

        ref.read(selectionProvider.notifier).exitSelectionMode();
        if (!context.mounted) return;
        appSnack(
          context,
          AppLocalizations.of(context).bulkAddedToQueue(songs.length),
        );
      },
    );
  }

  Widget _buildMoveToFolderButton(
      BuildContext context, WidgetRef ref, List<Song> songs, int count,
      {bool fileOnly = false}) {
    return _ActionButton(
      icon: AppIcons.folderMove,
      label: AppLocalizations.of(context).bulkMove,
      onTap: fileOnly
          ? null
          : () async {
              if (kDebugMode) {
                debugPrint("UI: Move Songs tapped for ${songs.length} songs");
              }

              if (!context.mounted) return;
              final storage = ref.read(storageServiceProvider);
              final rootPath = await storage.getMusicFolderPath();
              if (rootPath == null) {
                if (kDebugMode) {
                  debugPrint("UI: rootPath is null");
                }
                return;
              }

              if (context.mounted) {
                if (kDebugMode) {
                  debugPrint("UI: Opening folder picker...");
                }
                final targetPath = await showFolderPicker(context, rootPath);
                if (targetPath != null) {
                  if (kDebugMode) {
                    debugPrint("UI: Selected target path: $targetPath");
                  }
                  try {
                    for (final song in songs) {
                      await ref
                          .read(songsProvider.notifier)
                          .moveSong(song, targetPath);
                    }
                    ref.read(selectionProvider.notifier).exitSelectionMode();
                    if (!context.mounted) return;
                    if (context.mounted) {
                      appSnack(
                        context,
                        AppLocalizations.of(context)
                            .bulkMovedTo(songs.length, targetPath),
                      );
                    }
                  } catch (e) {
                    if (kDebugMode) {
                      debugPrint("UI: ERROR during move: $e");
                    }
                    if (context.mounted) {
                      appSnack(
                        context,
                        AppLocalizations.of(context).bulkMoveError('$e'),
                      );
                    }
                  }
                } else {
                  if (kDebugMode) {
                    debugPrint("UI: Folder picker cancelled");
                  }
                }
              }
            },
    );
  }

  Widget _buildSuggestLessButton(
      BuildContext context, WidgetRef ref, List<Song> songs, int count) {
    final userData = ref.read(userDataProvider);
    final allSuggestLess =
        songs.every((s) => userData.isSuggestLess(s.filename));

    return _ActionButton(
      icon: AppIcons.heartBroken,
      label: allSuggestLess
          ? AppLocalizations.of(context).songMenuSuggestMore
          : AppLocalizations.of(context).songMenuSuggestLess,
      color: allSuggestLess ? AppTokens.fgTertiary : null,
      onTap: () {
        if (!context.mounted) return;
        final filenames = songs.map((s) => s.filename).toList();
        ref
            .read(userDataProvider.notifier)
            .bulkToggleSuggestLess(filenames, !allSuggestLess);
        ref.read(selectionProvider.notifier).exitSelectionMode();
        if (!context.mounted) return;
        appSnack(
            context,
            allSuggestLess
                ? AppLocalizations.of(context).bulkWillSuggestMore(songs.length)
                : AppLocalizations.of(context)
                    .bulkWillSuggestLess(songs.length));
      },
    );
  }

  Widget _buildAddToNewPlaylistButton(
      BuildContext context, WidgetRef ref, List<Song> songs, int count) {
    return _ActionButton(
      icon: AppIcons.playlistAdd,
      label: AppLocalizations.of(context).playlistNewTitle,
      onTap: () async {
        final l10n = AppLocalizations.of(context);
        final filenames = songs.map((s) => s.filename).toList();
        final name = await showAppTextPrompt(
          context,
          title: l10n.playlistNewTitle,
          hintText: l10n.playlistNameHint,
          confirmLabel: l10n.actionCreate,
        );
        if (name == null) return;

        ref.read(userDataProvider.notifier).createPlaylist(
            name, filenames.isNotEmpty ? filenames.first : null);
        if (filenames.length > 1) {
          final playlists = ref.read(userDataProvider).playlists;
          final newPlaylist = playlists.lastWhere((p) => p.name == name);
          ref.read(userDataProvider.notifier).bulkAddSongsToPlaylist(
                newPlaylist.id,
                filenames.skip(1).toList(),
              );
        }
        ref.read(selectionProvider.notifier).exitSelectionMode();
        if (!context.mounted) return;
        appSnack(context, AppLocalizations.of(context).playlistCreated(name));
      },
    );
  }
}

enum _BulkDeleteChoice { removeFromLibrary, deleteFiles }

/// Offers the safe library removal next to the destructive file delete, so the
/// delete action never silently destroys files the user only wanted gone.
Future<_BulkDeleteChoice?> _showBulkDeleteChoice(
  BuildContext context,
  int count,
) {
  final l10n = AppLocalizations.of(context);
  return showDialog<_BulkDeleteChoice>(
    context: context,
    builder: (dialogContext) => AppDialog(
      title: l10n.bulkDeleteChoiceTitle,
      message: l10n.bulkDeleteChoiceMessage(count),
      actions: [
        AppDialogAction(
          label: l10n.actionCancel,
          onPressed: () => Navigator.pop(dialogContext),
        ),
        AppDialogAction(
          label: l10n.actionDeletePermanently,
          isDanger: true,
          onPressed: () =>
              Navigator.pop(dialogContext, _BulkDeleteChoice.deleteFiles),
        ),
        AppDialogAction(
          label: l10n.songMenuRemoveFromLibrary,
          isPrimary: true,
          onPressed: () =>
              Navigator.pop(dialogContext, _BulkDeleteChoice.removeFromLibrary),
        ),
      ],
    ),
  );
}

class _ActionButton extends StatelessWidget {
  final AppIconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;

  const _ActionButton({
    required this.icon,
    required this.label,
    this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? AppTokens.fg(AppTokens.aSecondary);
    final isDisabled = onTap == null;
    final tint =
        isDisabled ? effectiveColor.withValues(alpha: 0.3) : effectiveColor;

    return Pressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.s3,
          vertical: AppTokens.s2,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTokens.surface(1),
                shape: BoxShape.circle,
              ),
              child: AppIcon(icon, size: 22, color: tint),
            ),
            const SizedBox(height: AppTokens.s1 + 2),
            Text(
              label,
              style: AppTokens.meta(context).copyWith(color: tint),
            ),
          ],
        ),
      ),
    );
  }
}
