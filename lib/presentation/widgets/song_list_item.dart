import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../providers/selection_provider.dart';
import '../../services/audio_player_manager.dart';
import '../components/app_list_row.dart';
import '../components/pop_icon.dart';
import '../components/selection_marks.dart';
import '../components/song_cover_anchor.dart';
import '../tokens/app_tokens.dart';
import 'album_art_image.dart';
import 'song_options_menu.dart';
import 'audio_visualizer.dart';
import 'duration_display.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';

/// A song in any of the app's lists.
///
/// Thin wrapper over [AppListRow] — the row's anatomy, spacing, type and active
/// treatment come from there, so a song here and a song in the player's queue
/// read as the same object. What stays local is what is genuinely specific:
/// the Hero tag, the selection/visualizer overlays and the trailing actions.
class SongListItem extends ConsumerWidget {
  final Song song;
  final bool? isPlaying;
  final VoidCallback onTap;
  final bool showMenu;
  final String? heroTagPrefix;
  final String? playlistId;

  /// The list this row sits in, for select all and range selection.
  final List<Song>? selectionScope;

  const SongListItem({
    super.key,
    required this.song,
    this.isPlaying,
    required this.onTap,
    this.showMenu = true,
    this.heroTagPrefix,
    this.playlistId,
    this.selectionScope,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(
      songsByFilenameProvider
          .select((byFilename) => byFilename[this.song.filename] ?? this.song),
    );
    final settings = ref.watch(settingsProvider);
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final isSelectionMode =
        ref.watch(selectionProvider.select((s) => s.isSelectionMode));
    final isSelected = ref
        .watch(selectionProvider.select((s) => s.contains(this.song.filename)));
    final accent = AppTokens.accentOf(context, ref);

    final isSuggestLess = ref.watch(
      userDataProvider.select((data) => data.isSuggestLess(song.filename)),
    );
    final isFavorite = ref.watch(
      userDataProvider.select((data) => data.isFavorite(song.filename)),
    );

    // Unique per list so the same song in two lists does not collide.
    final heroTag = heroTagPrefix != null
        ? '${heroTagPrefix}_${song.filename}'
        : 'list_art_${song.filename}_${key.toString()}';

    return SongCoverScope(
        child: ValueListenableBuilder<Song?>(
      valueListenable: audioManager.currentSongNotifier,
      builder: (context, currentSong, _) {
        final effectiveIsPlaying =
            isPlaying ?? (currentSong?.filename == song.filename);

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.s3),
          child: AppListRow(
            accent: accent,
            isActive: isSelected || effectiveIsPlaying,
            isDimmed: isSuggestLess,
            strikeThrough: isSuggestLess,
            title: song.title,
            titleMaxLines: 1,
            onTap: isSelectionMode
                ? () => SongSelection.toggle(ref, song, scope: selectionScope)
                : onTap,
            onLongPress: () => SongSelection.longPress(
              ref,
              song,
              scope: selectionScope,
              orElse: () => showSongOptionsMenu(
                  context, ref, song.filename, song.title,
                  song: song, playlistId: playlistId),
            ),
            leading: _Artwork(
              song: song,
              heroTag: heroTag,
              isSelected: isSelected,
              isPlaying: effectiveIsPlaying,
              currentSong: currentSong,
              accent: accent,
              audioManager: audioManager,
              visualizerMode: settings.visualizerMode,
              coverFit: coverFitFor(settings.coverSizingMode),
            ),
            tall: true,
            subtitleWidget: _SongMeta(
              song: song,
              showDuration: settings.showSongDuration,
            ),
            trailing: !showMenu && !isSelectionMode
                ? null
                : SelectionTrailing(
                    selecting: isSelectionMode,
                    selected: isSelected,
                    accent: accent,
                    child: showMenu
                        ? _Actions(
                            song: song,
                            isFavorite: isFavorite,
                            accent: accent,
                            playlistId: playlistId,
                          )
                        : null,
                  ),
          ),
        );
      },
    ));
  }
}

/// Artist on its own line, then a quieter year / duration line, so each
/// fact gets room instead of competing on one row.
class _SongMeta extends StatelessWidget {
  final Song song;
  final bool showDuration;

  const _SongMeta({required this.song, required this.showDuration});

  @override
  Widget build(BuildContext context) {
    final double? epoch = song.songDateEpochSec;
    final int? year = epoch == null || epoch <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch((epoch * 1000).round()).year;
    final Duration? d = song.duration;
    final bool hasDuration = showDuration && d != null && d.inSeconds > 0;
    final List<String> meta = [
      if (year != null) '$year',
      if (hasDuration) DurationFormatter.format(d),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            meta.join('  \u00b7  '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTokens.meta(context).copyWith(
              color: AppTokens.fgTertiary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
        if (song.isRemote && !song.isAvailable) ...[
          const SizedBox(height: 2),
          Text(
            context.l10n.onlineUnavailable,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTokens.meta(context).copyWith(color: AppTokens.danger),
          ),
        ],
      ],
    );
  }
}

class _Artwork extends StatelessWidget {
  final Song song;
  final String heroTag;
  final bool isSelected;
  final bool isPlaying;
  final Song? currentSong;
  final Color accent;
  final AudioPlayerManager audioManager;
  final VisualizerMode visualizerMode;
  final BoxFit coverFit;

  const _Artwork({
    required this.song,
    required this.heroTag,
    required this.isSelected,
    required this.isPlaying,
    required this.currentSong,
    required this.accent,
    required this.audioManager,
    required this.visualizerMode,
    required this.coverFit,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Hero(
          tag: heroTag,
          child: AnimatedScale(
            duration: AppTokens.dBase,
            scale: isSelected ? 0.88 : 1.0,
            curve: AppTokens.cSpring,
            child: Stack(
              children: [
                SongCoverAnchor(
                  child: AppRowArt(
                    size: AppTokens.artSizeLarge,
                    child: AlbumArtImage(
                      url: song.coverUrl ?? '',
                      filename: song.filename,
                      width: AppTokens.artSizeLarge,
                      height: AppTokens.artSizeLarge,
                      fit: coverFit,
                      memCacheWidth: 140,
                    ),
                  ),
                ),
                Positioned.fill(
                  child: SelectionArtOverlay(
                    selected: isSelected,
                    accent: accent,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (isPlaying && !isSelected)
          Positioned.fill(
            child: StreamBuilder<PlayerState>(
              stream: audioManager.player.playerStateStream,
              builder: (context, snapshot) {
                final playing = snapshot.data?.playing ?? false;
                return PlayingVisualizerOverlay(
                  playing: playing && currentSong?.filename == song.filename,
                  mode: visualizerMode,
                  size: 22,
                  radius: AppTokens.brSm,
                );
              },
            ),
          ),
      ],
    );
  }
}

class _Actions extends ConsumerWidget {
  final Song song;
  final bool isFavorite;
  final Color accent;
  final String? playlistId;

  const _Actions({
    required this.song,
    required this.isFavorite,
    required this.accent,
    required this.playlistId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (song.playCount > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: AppTokens.accentWashAlpha),
              borderRadius: AppTokens.brPill,
            ),
            child: Text(
              '${song.playCount}',
              style: AppTokens.meta(context).copyWith(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
        PopIcon(
          isActive: isFavorite,
          activeColor: accent,
          inactiveColor: AppTokens.fgTertiary,
          size: 20,
          onTap: () => ref.read(userDataProvider.notifier).toggleFavorite(
                song.filename,
                remoteSong: song,
              ),
        ),
        Builder(
          builder: (btnContext) => IconButton(
            iconSize: 20,
            visualDensity: VisualDensity.compact,
            icon: AppIcon(
              AppIcons.moreVert,
              color: AppTokens.fgSecondary,
            ),
            onPressed: () {
              showSongOptionsMenu(
                context,
                ref,
                song.filename,
                song.title,
                song: song,
                playlistId: playlistId,
              );
            },
          ),
        ),
      ],
    );
  }
}
