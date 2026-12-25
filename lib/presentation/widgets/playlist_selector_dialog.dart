import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/l10n.dart';
import '../../providers/providers.dart';
import '../tokens/app_tokens.dart';
import '../components/app_feedback.dart';
import '../components/app_dialog.dart';
import '../components/app_list_row.dart';
import '../components/app_sheet.dart';
import '../components/selection_marks.dart';
import '../../models/playlist.dart';
import '../motion/motion.dart';
import '../tokens/app_icons.dart';

void showPlaylistSelector(
        BuildContext context, WidgetRef ref, String songFilename) =>
    showBulkPlaylistSelector(context, ref, [songFilename]);

void showBulkPlaylistSelector(
    BuildContext context, WidgetRef ref, List<String> songFilenames) {
  showAppSheet<void>(
    context,
    title: songFilenames.length == 1
        ? context.l10n.playlistDialogAddTo
        : context.l10n.playlistDialogBulkAddTo,
    builder: (_) => _PlaylistSelector(songFilenames: songFilenames),
  );
}

class _PlaylistSelector extends ConsumerStatefulWidget {
  final List<String> songFilenames;

  const _PlaylistSelector({required this.songFilenames});

  @override
  ConsumerState<_PlaylistSelector> createState() => _PlaylistSelectorState();
}

class _PlaylistSelectorState extends ConsumerState<_PlaylistSelector> {
  late Set<String> _selectedPlaylistIds;
  late bool? _isFavorite; // null means mixed, true means all, false means none
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final userData = ref.read(userDataProvider);

      if (widget.songFilenames.length == 1) {
        final songFilename = widget.songFilenames[0];
        _isFavorite = userData.isFavorite(songFilename);
        final selectedFilename = songFilename;
        _selectedPlaylistIds = userData.playlists
            .where((p) => !p.isRecommendation)
            .where((pl) =>
                pl.songs.any((ps) => ps.songFilename == selectedFilename))
            .map((pl) => pl.id)
            .toSet();
      } else {
        // Bulk mode
        int favoriteCount = 0;
        for (final f in widget.songFilenames) {
          if (userData.isFavorite(f)) favoriteCount++;
        }
        if (favoriteCount == 0) {
          _isFavorite = false;
        } else if (favoriteCount == widget.songFilenames.length) {
          _isFavorite = true;
        } else {
          _isFavorite = null; // Mixed
        }

        // For playlists in bulk mode, we only show as "selected" if ALL songs are in it?
        // Actually, maybe it's better to show as selected if ANY song is in it, or use a tri-state.
        // Let's use ANY for simplicity in initialization, but maybe null for mixed.
        _selectedPlaylistIds = {};
        final selectedFilenames = widget.songFilenames.toSet();
        for (final pl in userData.playlists.where((p) => !p.isRecommendation)) {
          if (pl.songs
              .any((ps) => selectedFilenames.contains(ps.songFilename))) {
            _selectedPlaylistIds.add(pl.id);
          }
        }
      }
      _initialized = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final userData = ref.watch(userDataProvider);
    final playlists =
        userData.playlists.where((p) => !p.isRecommendation).toList();
    final selectedFilenames = widget.songFilenames.toSet();
    final matchedFilenamesByPlaylist = <String, Set<String>>{};
    if (widget.songFilenames.length > 1) {
      for (final playlist in playlists) {
        final matched = <String>{};
        for (final playlistSong in playlist.songs) {
          if (selectedFilenames.contains(playlistSong.songFilename)) {
            matched.add(playlistSong.songFilename);
          }
        }
        matchedFilenamesByPlaylist[playlist.id] = matched;
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s2),
            children: [
              AppListRow(
                leading: const AppRowIcon(
                  icon: AppIcons.add,
                  size: AppTokens.artSize,
                ),
                title: context.l10n.playlistNewTitle,
                onTap: _createNew,
              ),
              _PickRow(
                title: context.l10n.libraryFavorites,
                icon: AppIcons.favorite,
                value: _isFavorite,
                onTap: () =>
                    setState(() => _isFavorite = !(_isFavorite ?? false)),
              ),
              ...playlists.map((playlist) {
                final isSelected = _selectedPlaylistIds.contains(playlist.id);
                // In bulk mode, we could also use tri-state for playlists
                final matchedCount =
                    matchedFilenamesByPlaylist[playlist.id]?.length ?? 0;
                final allIn = matchedCount == selectedFilenames.length;
                final anyIn = matchedCount > 0;

                return _PickRow(
                  title: playlist.name,
                  subtitle: context.l10n.queueSongCount(playlist.songs.length),
                  icon: AppIcons.playlist,
                  value: widget.songFilenames.length > 1
                      ? (allIn && isSelected
                          ? true
                          : (anyIn || isSelected ? null : false))
                      : isSelected,
                  onTap: () {
                    setState(() {
                      if (isSelected) {
                        _selectedPlaylistIds.remove(playlist.id);
                      } else {
                        _selectedPlaylistIds.add(playlist.id);
                      }
                    });
                  },
                );
              }),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.s5,
            AppTokens.s3,
            AppTokens.s5,
            AppTokens.s2,
          ),
          child: FilledButton(
            onPressed: () => _apply(playlists, matchedFilenamesByPlaylist),
            child: Text(context.l10n.actionDone),
          ),
        ),
      ],
    );
  }

  Future<void> _apply(
    List<Playlist> playlists,
    Map<String, Set<String>> matchedFilenamesByPlaylist,
  ) async {
    final notifier = ref.read(userDataProvider.notifier);
    final currentData = ref.read(userDataProvider);

    // Handle Favorites
    if (widget.songFilenames.length == 1) {
      if (_isFavorite != currentData.isFavorite(widget.songFilenames[0])) {
        await notifier.toggleFavorite(widget.songFilenames[0], sync: false);
      }
    } else {
      if (_isFavorite == true) {
        await notifier.bulkToggleFavorite(widget.songFilenames, true);
      } else if (_isFavorite == false) {
        await notifier.bulkToggleFavorite(widget.songFilenames, false);
      }
    }

    // Handle Playlists
    for (final pl in playlists) {
      final isSelected = _selectedPlaylistIds.contains(pl.id);

      if (widget.songFilenames.length == 1) {
        final songFilename = widget.songFilenames[0];
        final wasIn =
            matchedFilenamesByPlaylist[pl.id]?.contains(songFilename) ??
                pl.songs.any((ps) => ps.songFilename == songFilename);
        if (isSelected && !wasIn) {
          await notifier.addSongToPlaylist(pl.id, songFilename, sync: false);
        } else if (!isSelected && wasIn) {
          await notifier.removeSongFromPlaylist(pl.id, songFilename,
              sync: false);
        }
      } else {
        // Bulk mode
        // If isSelected is true, ensure ALL are in
        if (isSelected) {
          final existingFilenames = {
            for (final song in pl.songs) song.songFilename,
          };
          final songsToAdd = widget.songFilenames
              .where((f) => !existingFilenames.contains(f))
              .toList();
          if (songsToAdd.isNotEmpty) {
            await notifier.bulkAddSongsToPlaylist(pl.id, songsToAdd);
          }
        } else {
          // If isSelected is false, ensure NONE are in
          final existingFilenames = {
            for (final song in pl.songs) song.songFilename,
          };
          final songsToRemove =
              widget.songFilenames.where(existingFilenames.contains).toList();
          if (songsToRemove.isNotEmpty) {
            await notifier.bulkRemoveSongsFromPlaylist(pl.id, songsToRemove);
          }
        }
      }
    }

    if (mounted) {
      Navigator.pop(context);
      appSnack(context, context.l10n.playlistDialogUpdatedSelections);
    }
  }

  Future<void> _createNew() async {
    final name = await showAppTextPrompt(
      context,
      title: context.l10n.playlistNewTitle,
      hintText: context.l10n.playlistNameHint,
      confirmLabel: context.l10n.actionCreate,
    );
    if (name == null || !mounted) return;
    await _createNewPlaylistAndAdd(context, ref, name, widget.songFilenames);
  }

  Future<void> _createNewPlaylistAndAdd(BuildContext context, WidgetRef ref,
      String name, List<String> songFilenames) async {
    final notifier = ref.read(userDataProvider.notifier);
    final before = {
      for (final p in ref.read(userDataProvider).playlists) p.id,
    };
    await notifier.createPlaylist(
      name,
      songFilenames.length == 1 ? songFilenames.first : null,
    );
    if (!mounted) return;
    final created = ref
        .read(userDataProvider)
        .playlists
        .where((p) => !p.isRecommendation && !before.contains(p.id))
        .firstOrNull;
    if (created != null) {
      if (songFilenames.length > 1) {
        await notifier.bulkAddSongsToPlaylist(created.id, songFilenames);
        if (!mounted) return;
      }
      // Ticked, or Done would take the songs straight back out.
      setState(() => _selectedPlaylistIds.add(created.id));
    }
    if (context.mounted) {
      appSnack(context, context.l10n.playlistCreated(name));
    }
  }
}

/// One playlist to tick. A null [value] is the bulk "some of these songs are
/// already here" state.
class _PickRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final AppIconData icon;
  final bool? value;
  final VoidCallback onTap;

  const _PickRow({
    required this.title,
    this.subtitle,
    required this.icon,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: value ?? false,
      mixed: value == null,
      child: AppListRow(
        leading: AppRowIcon(icon: icon, size: AppTokens.artSize),
        title: title,
        titleMaxLines: 1,
        subtitle: subtitle,
        subtitleMaxLines: 1,
        trailing: SelectionCheck(
          selected: value ?? false,
          partial: value == null,
        ),
        onTap: () {
          MotionHaptics.selection();
          onTap();
        },
      ),
    );
  }
}
