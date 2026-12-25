import 'package:flutter/material.dart';
import '../routes/app_page_route.dart';
import '../components/ambient_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/youtube_playlist_link.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../providers/youtube_account_provider.dart';
import '../widgets/collection_cover.dart';
import '../widgets/duration_display.dart';
import 'song_list_screen.dart';
import 'select_songs_screen.dart';
import '../tokens/app_tokens.dart';
import '../components/app_sheet.dart';
import '../components/app_feedback.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';
import '../components/animated_removal.dart';
import '../utils/youtube_account_error_message.dart';
import '../components/app_list_row.dart';

class PlaylistsScreen extends ConsumerStatefulWidget {
  const PlaylistsScreen({super.key});

  @override
  ConsumerState<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends ConsumerState<PlaylistsScreen> {
  String _searchQuery = '';
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final songsAsync = ref.watch(songsProvider);
    final userData = ref.watch(userDataProvider);
    final youtubeLinks =
        ref.watch(youtubePlaylistLinksProvider).asData?.value ??
            const <String, YouTubePlaylistLink>{};

    return AmbientScaffold(
      appBar: AppBar(
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: context.l10n.playlistsSearchHint,
                  border: InputBorder.none,
                ),
                onChanged: (value) => setState(() => _searchQuery = value),
              )
            : Text(context.l10n.playlistsTitle),
        leading: _isSearching
            ? IconButton(
                onPressed: () {
                  setState(() {
                    _isSearching = false;
                    _searchQuery = '';
                    _searchController.clear();
                  });
                },
                icon: const AppIcon(AppIcons.arrowBack),
              )
            : null,
        actions: [
          IconButton(
            onPressed: () {
              setState(() {
                _isSearching = !_isSearching;
                if (!_isSearching) {
                  _searchQuery = '';
                  _searchController.clear();
                }
              });
            },
            icon: AppIcon(_isSearching ? AppIcons.close : AppIcons.search),
          ),
          IconButton(
            onPressed: () => _createPlaylist(context, ref, songsAsync),
            icon: const AppIcon(AppIcons.add),
            tooltip: context.l10n.playlistsCreate,
          ),
        ],
      ),
      body: songsAsync.when(
        skipLoadingOnReload: true,
        data: (songs) {
          var playlists =
              userData.playlists.where((p) => !p.isRecommendation).toList();
          final songsByFilename = ref.watch(songsByFilenameProvider);

          if (_searchQuery.isNotEmpty) {
            playlists = playlists
                .where((p) =>
                    p.name.toLowerCase().contains(_searchQuery.toLowerCase()))
                .toList();
          }

          if (playlists.isEmpty && _searchQuery.isEmpty) {
            return _buildEmptyState(context, songsAsync);
          }

          if (playlists.isEmpty && _searchQuery.isNotEmpty) {
            return Center(
              child: Text(context.l10n.playlistsNoMatches),
            );
          }

          return ListView.builder(
            padding:
                const EdgeInsets.symmetric(horizontal: AppListRow.bandMargin),
            itemCount: playlists.length,
            itemBuilder: (context, index) {
              final playlist = playlists[index];
              final playlistSongs = playlist.songs
                  .map((item) => songsByFilename[item.songFilename])
                  .whereType<Song>()
                  .toList();

              return RemovableEntry(
                key: ValueKey<String>('playlist_${playlist.id}'),
                id: playlist.id,
                child: AppListRow(
                  banded: true,
                  leading: AppRowArt(
                    child: CollectionCover(songs: playlistSongs),
                  ),
                  title: playlist.name,
                  titleMaxLines: 1,
                  subtitleWidget: CollectionDurationDisplay(
                    songs: playlistSongs,
                    showSongCount: true,
                    compact: true,
                    style: AppTokens.rowSubtitle(context),
                  ),
                  onTap: () => Navigator.push(
                    context,
                    AppPageRoute(
                      builder: (_) => SongListScreen(
                        title: playlist.name,
                        songs: playlistSongs,
                        playlistId: playlist.id,
                      ),
                    ),
                  ),
                  trailing: IconButton(
                    onPressed: () => _showPlaylistOptions(
                      context,
                      ref,
                      playlist.id,
                      playlist.name,
                      youtubeLinks[playlist.id],
                    ),
                    icon: const AppIcon(
                      AppIcons.more,
                      color: AppTokens.fgSecondary,
                    ),
                  ),
                ),
              );
            },
          );
        },
        loading: () => const AppLoading(),
        error: (e, _) => Center(
          child: Text(context.l10n.songListMergeError('$e')),
        ),
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    AsyncValue<List<Song>> songsAsync,
  ) =>
      AppEmptyState(
        icon: AppIcons.queue,
        title: context.l10n.playlistsEmptyTitle,
        message: context.l10n.playlistsEmptyMessage,
        actionIcon: AppIcons.add,
        actionLabel: context.l10n.playlistsCreate,
        onAction: () => _createPlaylist(context, ref, songsAsync),
      );

  Future<void> _createPlaylist(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<Song>> songsAsync,
  ) async {
    final songs = songsAsync.value;
    if (songs == null || songs.isEmpty) return;

    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      AppPageRoute(
        builder: (_) => SelectSongsScreen(
          songs: songs,
          title: context.l10n.playlistsCreate,
          isMerging: false,
          actionLabel: context.l10n.playlistsCreate,
          minSelection: 1,
        ),
      ),
    );

    if (result != null && context.mounted) {
      final selected = result['filenames'] as List<String>;
      if (selected.isNotEmpty) {
        final name = await _showNameDialog(context);
        if (name != null && name.isNotEmpty && context.mounted) {
          await ref
              .read(userDataProvider.notifier)
              .createPlaylist(name, selected.first);
          // Add remaining songs
          for (int i = 1; i < selected.length; i++) {
            await ref.read(userDataProvider.notifier).addSongToPlaylist(
                  ref.read(userDataProvider).playlists.first.id,
                  selected[i],
                );
          }
        }
      }
    }
  }

  Future<String?> _showNameDialog(BuildContext context) async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.playlistNameHint),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: context.l10n.playlistsNameHint,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(context.l10n.actionCreate),
          ),
        ],
      ),
    );
  }

  void _showPlaylistOptions(
    BuildContext context,
    WidgetRef ref,
    String playlistId,
    String playlistName,
    YouTubePlaylistLink? youtubeLink,
  ) {
    // A linked playlist outlives the session, but syncing it does not: hide the
    // action instead of offering one that can only fail. Turning YouTube off
    // hides it too, since there is then no account surface at all.
    final signedIn = ref.read(settingsProvider).youtubeEnabled &&
        (ref.read(youtubeAccountProvider).asData?.value.signedIn ?? false);
    showAppSheet(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (youtubeLink != null && signedIn)
            AppSheetAction(
              icon: AppIcons.syncAlt,
              label: context.l10n.playlistSyncFromYoutube,
              onTap: () {
                Navigator.pop(context);
                _syncFromYoutube(context, ref, youtubeLink);
              },
            ),
          AppSheetAction(
            icon: AppIcons.edit,
            label: context.l10n.actionRename,
            onTap: () {
              Navigator.pop(context);
              _showRenameDialog(context, ref, playlistId, playlistName);
            },
          ),
          AppSheetAction(
            icon: AppIcons.delete,
            label: context.l10n.actionDelete,
            isDanger: true,
            onTap: () {
              Navigator.pop(context);
              final notifier = ref.read(userDataProvider.notifier);
              AnimatedRemoval.run(
                playlistId,
                () async {
                  await notifier.deletePlaylist(playlistId);
                  // The link row went with the playlist; the account screen
                  // must stop offering to sync it.
                  ref.invalidate(youtubePlaylistLinksProvider);
                },
              );
            },
          ),
        ],
      ),
    );
  }

  /// Pulls new tracks from the linked account playlist. Additive only.
  Future<void> _syncFromYoutube(
    BuildContext context,
    WidgetRef ref,
    YouTubePlaylistLink link,
  ) async {
    final l10n = context.l10n;
    try {
      final summary =
          await ref.read(youtubeAccountProvider.notifier).syncPlaylist(link);
      if (!context.mounted) return;
      if (summary.added == 0) {
        appSnack(
            context, l10n.youtubeAccountSyncUpToDate(summary.playlistName));
      } else {
        appSnack(
          context,
          l10n.youtubeAccountSyncDone(summary.added, summary.playlistName),
          tone: AppTone.success,
        );
      }
    } on Object catch (error) {
      if (!context.mounted) return;
      appSnack(
        context,
        YouTubeAccountErrorMessage.forError(error, l10n),
        tone: AppTone.danger,
      );
    }
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    WidgetRef ref,
    String playlistId,
    String currentName,
  ) async {
    final controller = TextEditingController(text: currentName);
    final newName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.songListRenamePlaylist),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(context.l10n.actionRename),
          ),
        ],
      ),
    );

    if (newName != null && newName.isNotEmpty && newName != currentName) {
      await ref
          .read(userDataProvider.notifier)
          .updatePlaylistName(playlistId, newName);
    }
  }
}
