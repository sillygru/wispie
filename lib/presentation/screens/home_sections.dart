import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/play_source.dart';
import '../../l10n/l10n.dart';
import '../../models/playlist.dart';
import '../../models/queue_snapshot.dart';
import '../../models/song.dart';
import '../../providers/mixed_playlists_provider.dart';
import '../../providers/providers.dart';
import '../../providers/queue_history_provider.dart';
import '../../providers/recent_albums_provider.dart';
import '../../services/audio_player_manager.dart';
import '../components/app_dialog.dart';
import '../components/app_feedback.dart';
import '../components/app_icon.dart';
import '../components/app_media_card.dart';
import '../components/app_section_header.dart';
import '../components/app_sheet.dart';
import '../components/player_track_row.dart';
import '../components/song_actions.dart';
import '../player_panel/player_panel.dart';
import '../routes/app_page_route.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import '../utils/queue_label.dart';
import '../utils/wide_layout.dart';
import '../widgets/collection_cover.dart';
import '../widgets/song_options_menu.dart';
import 'song_list_screen.dart';
import 'unified_player_screen.dart';
import '../components/app_round_button.dart';
import '../components/app_surface.dart';
import '../components/transport_controls.dart';
import '../widgets/album_art_image.dart';
import '../widgets/song_list_item.dart';
import 'play_history_screen.dart';
import 'player/queue_page.dart';
import '../components/queue_cover_mosaic.dart';

/// Cards in a strip that scrolls sideways, under its heading.
class _Strip extends StatelessWidget {
  final Widget header;
  final int count;
  final Widget Function(BuildContext context, int index) card;

  const _Strip({required this.header, required this.count, required this.card});

  static const double cardSize = 132;

  /// One line for the title and one for what is under it.
  static double _height(BuildContext context) {
    final text = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25);
    return cardSize + AppTokens.s3 + text.scale(22) + 2 + text.scale(18);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SizedBox(
            height: _height(context),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.gutter),
              itemCount: count,
              separatorBuilder: (_, __) => const SizedBox(width: AppTokens.s3),
              itemBuilder: card,
            ),
          ),
        ],
      );
}

/// What is in the queue now, one tap away from going on.
class HomeKeepListeningSection extends ConsumerWidget {
  const HomeKeepListeningSection({super.key});

  static const double _cover = 128;
  static const double _padding = AppTokens.s3;
  static const double _disc = 50;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(audioPlayerManagerProvider);
    final l10n = context.l10n;
    return ValueListenableBuilder<Song?>(
      valueListenable: manager.currentSongNotifier,
      builder: (context, song, _) {
        if (song == null) return const SizedBox.shrink();
        final String album = song.album.trim();
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.gutter,
            AppTokens.s1,
            AppTokens.gutter,
            0,
          ),
          child: AppSurface(
            padding: const EdgeInsets.all(_padding),
            onTap: PlayerPanel.open,
            child: Row(
              children: [
                AlbumArtImage(
                  url: song.coverUrl ?? '',
                  filename: song.filename,
                  width: _cover,
                  height: _cover,
                  borderRadius: AppTokens.rPanel - _padding,
                  memCacheWidth: (_cover * 3).toInt(),
                ),
                const SizedBox(width: AppTokens.s4),
                Expanded(
                  child: SizedBox(
                    height: _cover,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: AppTokens.s1),
                        Text(
                          l10n.homeKeepListening,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTokens.rowSubtitle(context),
                        ),
                        const SizedBox(height: 2),
                        Flexible(
                          child: Text(
                            album.isEmpty ? song.title : album,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTokens.paneTitle(context),
                          ),
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            Expanded(
                              child: QueueAhead(
                                builder: (context, _, count) => Text(
                                  l10n.homeSongsLeft(count),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTokens.rowSubtitle(context),
                                ),
                              ),
                            ),
                            ValueListenableBuilder<bool>(
                              valueListenable: manager.playingNotifier,
                              builder: (context, playing, _) => AppRoundButton(
                                size: _disc,
                                solid: true,
                                tooltip: playing
                                    ? l10n.songListPause
                                    : l10n.songListPlay,
                                glyphBuilder: (color) => PlayPauseMorphIcon(
                                  playing: playing,
                                  size: _disc * 0.5,
                                  color: color,
                                ),
                                onTap: manager.togglePlayPause,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

final _playedLastProvider = Provider<List<Song>>((ref) {
  const int shown = 5;
  final played = ref.watch(lastPlayedTimestampsProvider).value;
  if (played == null) return const [];
  final byFilename = ref.watch(songsByFilenameProvider);
  final entries = played.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return [
    for (final entry in entries)
      if (byFilename[entry.key] case final song?) song,
  ].take(shown).toList();
});

/// The most recent songs, newest first.
class HomePlayedLastSection extends ConsumerWidget {
  const HomePlayedLastSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(_playedLastProvider);
    if (songs.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHeader(
          large: true,
          label: context.l10n.homePlayedLast,
          actionLabel: context.l10n.actionSeeAll,
          onActionTap: () => context.pushApp(const PlayHistoryScreen()),
        ),
        for (final song in songs)
          SongListItem(
            key: ValueKey(song.filename),
            song: song,
            heroTagPrefix: 'home_last',
            onTap: () => ref.read(audioPlayerManagerProvider).playSong(
                  song,
                  contextQueue: songs,
                  origin: PlayOrigin.home,
                ),
          ),
      ],
    );
  }
}

/// Albums played in the last seven days.
class HomeWeekSection extends ConsumerWidget {
  const HomeWeekSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _AlbumStrip(
        label: context.l10n.homeThisWeek,
        albums: ref.watch(recentAlbumsProvider).week,
      );
}

/// Albums from the month before that.
class HomeEarlierSection extends ConsumerWidget {
  const HomeEarlierSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _AlbumStrip(
        label: context.l10n.homeEarlier,
        albums: ref.watch(recentAlbumsProvider).earlier,
      );
}

class _AlbumStrip extends StatelessWidget {
  final String label;
  final List<RecentAlbum> albums;

  const _AlbumStrip({required this.label, required this.albums});

  @override
  Widget build(BuildContext context) {
    if (albums.isEmpty) return const SizedBox.shrink();
    return _Strip(
      header: AppSectionHeader(large: true, label: label),
      count: albums.length,
      card: (context, index) {
        final album = albums[index];
        final String title = context.l10n.albumLabel(album.name);
        final String artist = album.songs.first.artist;
        return AppMediaCard(
          size: _Strip.cardSize,
          title: title,
          subtitle: artist,
          subtitleMaxLines: 1,
          artwork: CollectionCover(songs: album.songs, size: _Strip.cardSize),
          onTap: () => context.pushApp(
            SongListScreen(
              title: title,
              songs: album.songs,
              isAlbum: true,
              albumName: album.name,
              artistName: artist,
            ),
          ),
        );
      },
    );
  }
}

/// The listener's own playlists, then the automatic ones, in one strip.
class HomePlaylistsSection extends ConsumerWidget {
  const HomePlaylistsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final byFilename = ref.watch(songsByFilenameProvider);
    final own = ref.watch(userDataProvider.select((data) => data.playlists));
    final pins = ref.watch(
      userDataProvider.select((data) => data.recommendationPreferences),
    );
    final all = [
      ...own.where((playlist) => !playlist.isRecommendation),
      ...ref.watch(mixedPlaylistsProvider),
    ];
    final playlists = <(Playlist, List<Song>)>[
      for (final playlist in all)
        if (_songsOf(
          byFilename,
          playlist.songs.map((song) => song.songFilename),
        )
            case final songs when songs.isNotEmpty)
          (playlist, songs),
    ];
    if (playlists.isEmpty) return const SizedBox.shrink();
    return _Strip(
      header: AppSectionHeader(
        large: true,
        label: context.l10n.playlistsTitle,
      ),
      count: playlists.length,
      card: (context, index) {
        final (playlist, songs) = playlists[index];
        final bool automatic = playlist.isRecommendation;
        final bool pinned = pins[playlist.id]?.isPinned ?? false;
        return AppMediaCard(
          size: _Strip.cardSize,
          title: playlist.name,
          subtitle: automatic
              ? context.l10n.homeMadeForYou
              : context.l10n.libraryTrackCount(songs.length),
          subtitleMaxLines: 1,
          artwork: CollectionCover(songs: songs, size: _Strip.cardSize),
          badge: automatic && pinned
              ? AppIcon(
                  AppIcons.pushPin,
                  size: 14,
                  color: AppTokens.accentOf(context, ref),
                )
              : null,
          onTap: () => context.pushApp(
            SongListScreen(
              title: playlist.name,
              songs: songs,
              playlistId: playlist.id,
            ),
          ),
          onLongPress: automatic
              ? () => _showMixOptions(
                    context,
                    ref,
                    playlist.id,
                    playlist.name,
                    playlist.description,
                    songs,
                    pinned,
                  )
              : null,
        );
      },
    );
  }
}

class HomeQueuesSection extends ConsumerWidget {
  const HomeQueuesSection({super.key});

  static const int _shown = 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queues = (ref.watch(queueHistoryProvider).value ?? const [])
        .take(_shown)
        .toList();
    if (queues.isEmpty) return const SizedBox.shrink();
    final byFilename = ref.watch(songsByFilenameProvider);
    return _Strip(
      header: AppSectionHeader(
        large: true,
        label: context.l10n.homeRecentQueues,
        actionLabel: context.l10n.actionSeeAll,
        onActionTap: () => PlayerPanel.open(
          initialPane: PlayerPane.queue,
          queueShowsHistory: true,
        ),
      ),
      count: queues.length,
      card: (context, index) {
        final queue = queues[index];
        final songs = _songsOf(byFilename, queue.songFilenames);
        return AppMediaCard(
          size: _Strip.cardSize,
          title: queueLabel(context, queue, songs),
          subtitle: queueTime(context, queue.createdDateTime),
          subtitleMaxLines: 1,
          artwork: QueueCoverMosaic(
            songs: songs,
            accent: AppTokens.accentOf(context, ref),
            seed: queue.id,
            size: _Strip.cardSize,
          ),
          onTap: () => _showQueueApplySheet(
            context,
            ref,
            queue,
            ref.read(audioPlayerManagerProvider),
          ),
        );
      },
    );
  }
}

/// Songs as covers. Tapping one plays it and carries on through the rest.
class _SongStrip extends ConsumerWidget {
  final String label;
  final List<Song> songs;

  const _SongStrip({required this.label, required this.songs});

  static const int _shown = 20;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (songs.isEmpty) return const SizedBox.shrink();
    return _Strip(
      header: AppSectionHeader(
        large: true,
        label: label,
      ),
      count: songs.length.clamp(0, _shown),
      card: (context, index) {
        final song = songs[index];
        return AppMediaCard(
          size: _Strip.cardSize,
          title: song.title,
          subtitle: song.artist,
          subtitleMaxLines: 1,
          artwork: CollectionCover(songs: [song], size: _Strip.cardSize),
          onTap: () => ref.read(audioPlayerManagerProvider).playSong(
                song,
                contextQueue: songs,
                origin: PlayOrigin.home,
              ),
          onLongPress: () => showSongOptionsMenu(
            context,
            ref,
            song.filename,
            song.title,
            song: song,
          ),
        );
      },
    );
  }
}

class HomeQuickPicksSection extends ConsumerWidget {
  const HomeQuickPicksSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _SongStrip(
        label: context.l10n.homeQuickPicks,
        songs: ref.watch(recommendationsProvider),
      );
}

class HomeFavoritesSection extends ConsumerWidget {
  const HomeFavoritesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _SongStrip(
        label: context.l10n.libraryFavorites,
        songs: _songsOf(
          ref.watch(songsByFilenameProvider),
          ref.watch(userDataProvider.select((data) => data.favorites)),
        ),
      );
}

/// Artists by how often their songs were played.
final topArtistsProvider = Provider<List<(String, List<Song>)>>((ref) {
  const int shown = 20;
  final ranked = [
    for (final MapEntry(key: name, value: songs)
        in ref.watch(artistMapProvider).entries)
      if (name.trim().isNotEmpty && songs.isNotEmpty)
        (
          name: name,
          songs: songs,
          plays: songs.fold<int>(0, (sum, song) => sum + song.playCount),
        ),
  ]..sort((a, b) => b.plays.compareTo(a.plays));
  return [for (final a in ranked.take(shown)) (a.name, a.songs)];
});

class HomeArtistsSection extends ConsumerWidget {
  const HomeArtistsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(topArtistsProvider);
    if (artists.isEmpty) return const SizedBox.shrink();
    return _Strip(
      header: AppSectionHeader(
        large: true,
        label: context.l10n.searchFilterArtists,
      ),
      count: artists.length,
      card: (context, index) {
        final (name, songs) = artists[index];
        return AppMediaCard(
          size: _Strip.cardSize,
          title: name,
          subtitle: context.l10n.libraryTrackCount(songs.length),
          subtitleMaxLines: 1,
          artwork: CollectionCover(songs: songs, size: _Strip.cardSize),
          onTap: () => songActionGoToArtistByName(context, ref, name),
        );
      },
    );
  }
}

/// Resolves filenames to songs, in order. Deleted tracks drop out.
List<Song> _songsOf(Map<String, Song> byFilename, Iterable<String> filenames) =>
    [
      for (final filename in filenames)
        if (byFilename[filename] case final song?) song,
    ];

const double _queueSheetListHeight = 360;

void _showQueueApplySheet(
  BuildContext context,
  WidgetRef ref,
  QueueSnapshot snapshot,
  AudioPlayerManager audioManager,
) {
  showAppSheet(
    context,
    title: queueLabel(
      context,
      snapshot,
      _songsOf(ref.read(songsByFilenameProvider), snapshot.songFilenames),
    ),
    builder: (sheetContext) => Consumer(
      builder: (ctx, innerRef, _) {
        final songsAsync =
            innerRef.watch(queueSnapshotSongsProvider(snapshot.id));

        return songsAsync.when(
          skipLoadingOnReload: true,
          loading: () => const SizedBox(height: 120, child: AppLoading()),
          error: (_, __) => const SizedBox(height: 80),
          data: (songs) => Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.gutter,
              0,
              AppTokens.gutter,
              AppTokens.s4,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (WideLayout.isWide(ctx)) ...[
                  SizedBox(
                    height: _queueSheetListHeight,
                    child: ListView.builder(
                      itemCount: songs.length,
                      itemBuilder: (_, i) => PlayerTrackRow(
                        song: songs[i],
                        accent: AppTokens.accentOf(ctx, innerRef),
                        index: i,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTokens.s4),
                ],
                Text(
                  context.l10n.libraryTrackCount(songs.length),
                  style: AppTokens.meta(context),
                ),
                const SizedBox(height: AppTokens.s4),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    audioManager.replaceQueue(
                      songs,
                      playlistId: snapshot.source,
                      forceLinear: true,
                      clearCurrentSong: true,
                      origin: PlayOrigin.history,
                    );
                    appSnack(
                      context,
                      context.l10n.homePlayingCount(songs.length),
                      actionLabel: context.l10n.homeOpenPlayer,
                      onAction: PlayerPanel.open,
                    );
                  },
                  icon: const AppIcon(AppIcons.play),
                  label: Text(context.l10n.homePlayNow),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 50),
                  ),
                ),
                const SizedBox(height: AppTokens.s2),
                // Secondary action: a neutral tonal fill, not an outline.
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    audioManager.setPendingQueueReplacement(
                      songs,
                      playlistId: snapshot.source,
                    );
                    appSnack(
                      context,
                      context.l10n.homePlayAfterCount(songs.length),
                      actionLabel: context.l10n.actionCancel,
                      onAction: audioManager.cancelPendingQueueReplacement,
                    );
                  },
                  icon: const AppIcon(AppIcons.skipNext),
                  label: Text(context.l10n.homePlayAfterCurrent),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                    backgroundColor: AppTokens.surface(2),
                    foregroundColor: AppTokens.fgPrimary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

void _showMixOptions(
  BuildContext context,
  WidgetRef ref,
  String id,
  String currentTitle,
  String? description,
  List<Song> songs,
  bool isPinned,
) {
  showAppSheet(
    context,
    title: currentTitle,
    builder: (sheetContext) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSheetAction(
          icon: AppIcons.playlistAdd,
          label: context.l10n.homeSaveToNewPlaylist,
          onTap: () async {
            Navigator.pop(sheetContext);
            final name = await showAppTextPrompt(
              context,
              title: context.l10n.playlistNameHint,
              initialValue: currentTitle,
            );
            if (name == null || !context.mounted) return;

            final notifier = ref.read(userDataProvider.notifier);
            await notifier.createPlaylist(name, songs.first.filename);
            if (songs.length > 1) {
              final newPlaylistId =
                  ref.read(userDataProvider).playlists.first.id;
              await notifier.bulkAddSongsToPlaylist(
                newPlaylistId,
                songs.skip(1).map((s) => s.filename).toList(),
              );
            }
            if (context.mounted) {
              appSnack(context, context.l10n.playlistCreated(name),
                  tone: AppTone.success);
            }
          },
        ),
        AppSheetAction(
          icon: isPinned ? AppIcons.pushPin : AppIcons.pushPin,
          label: isPinned
              ? context.l10n.homeUnpin
              : context.l10n.homePinRecommendation,
          onTap: () {
            Navigator.pop(sheetContext);
            ref.read(userDataProvider.notifier).pinRecommendation(
                  id,
                  !isPinned,
                  songs: !isPinned ? songs : null,
                  title: currentTitle,
                  description: description,
                );
          },
        ),
        AppSheetAction(
          icon: AppIcons.edit,
          label: context.l10n.homeRenameRecommendation,
          onTap: () async {
            Navigator.pop(sheetContext);
            final newName = await showAppTextPrompt(
              context,
              title: context.l10n.homeRenameRecommendationTitle,
              initialValue: currentTitle,
            );
            if (newName == null) return;
            ref.read(userDataProvider.notifier).renameRecommendation(
                  id,
                  newName,
                  songs: songs,
                  description: description,
                );
          },
        ),
        AppSheetAction(
          icon: AppIcons.delete,
          label: context.l10n.homeRemoveRecommendation,
          isDanger: true,
          onTap: () async {
            Navigator.pop(sheetContext);
            final confirmed = await showAppConfirm(
              context,
              title: context.l10n.homeRemoveRecommendationTitle,
              message:
                  context.l10n.homeRemoveRecommendationMessage(currentTitle),
              confirmLabel: context.l10n.queueActionRemove,
              isDanger: true,
            );
            if (confirmed == true) {
              ref.read(userDataProvider.notifier).removeRecommendation(id);
            }
          },
        ),
      ],
    ),
  );
}
