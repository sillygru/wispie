import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../providers/selection_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/audio_player_manager.dart';
import '../components/app_list_row.dart';
import '../components/selection_marks.dart';
import '../components/song_cover_anchor.dart';
import '../components/song_swipe.dart';
import '../components/swipe_band.dart';
import '../tokens/app_tokens.dart';
import 'album_art_image.dart';
import 'song_options_menu.dart';
import 'audio_visualizer.dart';
import 'duration_display.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';

/// A song in any of the app's lists, with an action from settings on a swipe to
/// either side.
class SongListItem extends ConsumerWidget {
  final Song song;
  final bool? isPlaying;
  final VoidCallback onTap;
  final bool showMenu;
  final String? heroTagPrefix;
  final String? playlistId;

  /// The list this row sits in, for select all and range selection.
  final List<Song>? selectionScope;

  /// Replaces the artist line, for lists where the artist is a given.
  final String? subtitle;

  /// Replace the two lines of text, for search hits that mark what matched.
  final Widget? titleWidget;
  final Widget? subtitleWidget;

  /// Runs before a hold selects the song or opens its menu.
  final VoidCallback? onBeforeSelect;

  /// Shows this instead of the cover, for the songs of a single album. The
  /// second line then only appears with a [subtitle].
  final int? trackNumber;

  /// Room kept at the end of the row for a rail drawn over the list.
  final double endInset;

  const SongListItem({
    super.key,
    required this.song,
    this.isPlaying,
    required this.onTap,
    this.showMenu = true,
    this.heroTagPrefix,
    this.playlistId,
    this.selectionScope,
    this.subtitle,
    this.titleWidget,
    this.subtitleWidget,
    this.onBeforeSelect,
    this.trackNumber,
    this.endInset = 0,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(
      songsByFilenameProvider
          .select((byFilename) => byFilename[this.song.filename] ?? this.song),
    );
    // One row per visible song: watch only what the row draws, so a settings
    // slider drag does not rebuild the whole list each tick.
    final settings = ref.watch(settingsProvider.select((s) => (
          visualizerMode: s.visualizerMode,
          coverSizingMode: s.coverSizingMode,
          showSongDuration: s.showSongDuration,
          swipeRight: s.swipeRightAction,
          swipeLeft: s.swipeLeftAction,
        )));
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final isSelectionMode =
        ref.watch(selectionProvider.select((s) => s.isSelectionMode));
    final isSelected = ref
        .watch(selectionProvider.select((s) => s.contains(this.song.filename)));

    final isSuggestLess = ref.watch(
      userDataProvider.select((data) => data.isSuggestLess(song.filename)),
    );

    // Unique per list so the same song in two lists does not collide.
    final heroTag = heroTagPrefix != null
        ? '${heroTagPrefix}_${song.filename}'
        : 'list_art_${song.filename}_${key.toString()}';

    final bool numbered = trackNumber != null;

    return SongCoverScope(
        child: _IsCurrentSongBuilder(
      notifier: audioManager.currentSongNotifier,
      filename: song.filename,
      builder: (context, isCurrent) {
        final effectiveIsPlaying = isPlaying ?? isCurrent;

        void openMenu() => showSongOptionsMenu(
              context,
              ref,
              song.filename,
              song.title,
              song: song,
              playlistId: playlistId,
            );

        final row = AppListRow(
          banded: true,
          isActive: effectiveIsPlaying,
          isSelected: isSelected,
          isDimmed: isSuggestLess,
          strikeThrough: isSuggestLess,
          title: song.title,
          titleMaxLines: 1,
          titleWidget: titleWidget,
          onTap: isSelectionMode
              ? () {
                  onBeforeSelect?.call();
                  SongSelection.toggle(ref, song, scope: selectionScope);
                }
              : onTap,
          onLongPress: () {
            onBeforeSelect?.call();
            SongSelection.longPress(
              ref,
              song,
              scope: selectionScope,
              orElse: openMenu,
            );
          },
          leading: trackNumber != null
              ? _TrackNumber(
                  number: trackNumber!,
                  isCurrent: effectiveIsPlaying,
                  audioManager: audioManager,
                  visualizerMode: settings.visualizerMode,
                )
              : _Artwork(
                  song: song,
                  heroTag: heroTag,
                  isPlaying: effectiveIsPlaying,
                  isCurrent: isCurrent,
                  audioManager: audioManager,
                  visualizerMode: settings.visualizerMode,
                  coverFit: coverFitFor(settings.coverSizingMode),
                ),
          subtitleWidget: subtitleWidget ??
              (numbered && subtitle == null
                  ? null
                  : _SongMeta(song: song, lead: subtitle ?? song.artist)),
          trailing: !showMenu && !isSelectionMode
              ? null
              : SelectionTrailing(
                  selecting: isSelectionMode,
                  selected: isSelected,
                  child: showMenu
                      ? _Actions(
                          song: song,
                          showDuration: settings.showSongDuration,
                          onMenu: openMenu,
                        )
                      : null,
                ),
        );

        return SwipeBand(
          enabled: !isSelectionMode && showMenu,
          startAction: settings.swipeRight.bandAction(
            context,
            ref,
            song,
            openMenu: openMenu,
          ),
          endAction: settings.swipeLeft.bandAction(
            context,
            ref,
            song,
            openMenu: openMenu,
          ),
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: AppListRow.bandMargin,
              end: AppListRow.bandMargin + endInset,
            ),
            child: row,
          ),
        );
      },
    ));
  }
}

class _SongMeta extends StatelessWidget {
  final Song song;
  final String lead;

  const _SongMeta({required this.song, required this.lead});

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(
          text: lead,
          children: [
            if (song.isRemote && !song.isAvailable)
              TextSpan(
                text: ', ${context.l10n.onlineUnavailable}',
                style: const TextStyle(color: AppTokens.danger),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
}

class _TrackNumber extends ConsumerWidget {
  final int number;
  final bool isCurrent;
  final AudioPlayerManager audioManager;
  final VisualizerMode visualizerMode;

  const _TrackNumber({
    required this.number,
    required this.isCurrent,
    required this.audioManager,
    required this.visualizerMode,
  });

  static const double _width = 28;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      width: _width,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: isCurrent && visualizerMode != VisualizerMode.off
            ? ValueListenableBuilder<bool>(
                valueListenable: audioManager.playingNotifier,
                builder: (context, playing, _) => AudioVisualizer(
                  color: ref.watch(playingAccentProvider),
                  width: AppTokens.iconSm,
                  height: AppTokens.iconSm,
                  isPlaying: playing,
                  mode: visualizerMode,
                ),
              )
            : Text(
                '$number',
                maxLines: 1,
                style: AppTokens.rowSubtitle(context).copyWith(
                  fontSize: 15,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  final Song song;
  final String heroTag;
  final bool isPlaying;
  final bool isCurrent;
  final AudioPlayerManager audioManager;
  final VisualizerMode visualizerMode;
  final BoxFit coverFit;

  const _Artwork({
    required this.song,
    required this.heroTag,
    required this.isPlaying,
    required this.isCurrent,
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
          child: SongCoverAnchor(
            child: AppRowArt(
              size: AppTokens.artSizeSong,
              child: AlbumArtImage(
                url: song.coverUrl ?? '',
                filename: song.filename,
                width: AppTokens.artSizeSong,
                height: AppTokens.artSizeSong,
                fit: coverFit,
                memCacheWidth: 190,
              ),
            ),
          ),
        ),
        if (isPlaying)
          Positioned.fill(
            child: StreamBuilder<PlayerState>(
              stream: audioManager.player.playerStateStream,
              builder: (context, snapshot) {
                final playing = snapshot.data?.playing ?? false;
                return PlayingVisualizerOverlay(
                  playing: playing && isCurrent,
                  mode: visualizerMode,
                  size: 24,
                  radius: AppTokens.brSm,
                );
              },
            ),
          ),
      ],
    );
  }
}

/// The heart shows only on a liked song; liking is done from the menu, a swipe
/// or the player.
class _Actions extends ConsumerWidget {
  final Song song;
  final bool showDuration;
  final VoidCallback onMenu;

  const _Actions({
    required this.song,
    required this.showDuration,
    required this.onMenu,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isFavorite = ref.watch(
      userDataProvider.select((data) => data.isFavorite(song.filename)),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isFavorite)
          AppIcon(
            AppIcons.favoriteSolid,
            size: 17,
            color: AppTokens.blush,
            semanticLabel: context.l10n.bulkFavorite,
          ),
        if (showDuration && (song.duration?.inSeconds ?? 0) > 0)
          Padding(
            padding: const EdgeInsets.only(left: AppTokens.s3),
            child: Text(
              DurationFormatter.format(song.duration),
              style: AppTokens.rowSubtitle(context).copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        IconButton(
          iconSize: 20,
          visualDensity: VisualDensity.compact,
          tooltip: context.l10n.songMenuTitle,
          icon: const AppIcon(AppIcons.more, color: AppTokens.fgSecondary),
          onPressed: onMenu,
        ),
      ],
    );
  }
}

/// Rebuilds only when [filename] becomes or stops being the current song.
/// A plain listener on the current song rebuilt every visible row on each
/// track change, which landed in the same frame as the player's own work.
class _IsCurrentSongBuilder extends StatefulWidget {
  final ValueListenable<Song?> notifier;
  final String filename;
  final Widget Function(BuildContext context, bool isCurrent) builder;

  const _IsCurrentSongBuilder({
    required this.notifier,
    required this.filename,
    required this.builder,
  });

  @override
  State<_IsCurrentSongBuilder> createState() => _IsCurrentSongBuilderState();
}

class _IsCurrentSongBuilderState extends State<_IsCurrentSongBuilder> {
  late bool _isCurrent = _read();

  bool _read() => widget.notifier.value?.filename == widget.filename;

  void _onChanged() {
    final bool next = _read();
    if (next != _isCurrent) setState(() => _isCurrent = next);
  }

  @override
  void initState() {
    super.initState();
    widget.notifier.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(_IsCurrentSongBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notifier != widget.notifier) {
      oldWidget.notifier.removeListener(_onChanged);
      widget.notifier.addListener(_onChanged);
    }
    _isCurrent = _read();
  }

  @override
  void dispose() {
    widget.notifier.removeListener(_onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _isCurrent);
}
