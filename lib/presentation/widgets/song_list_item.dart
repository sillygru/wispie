import 'dart:async';

import 'package:flutter/foundation.dart';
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
import '../components/favorite_heart_button.dart';
import '../components/pop_icon.dart';
import '../components/selection_marks.dart';
import '../components/song_actions.dart';
import '../components/song_cover_anchor.dart';
import '../components/swipe_band.dart';
import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';
import 'album_art_image.dart';
import 'song_options_menu.dart';
import 'audio_visualizer.dart';
import 'duration_display.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';

/// A song in any of the app's lists.
///
/// Each song is a band of its own across the page: pull it right to queue it,
/// left for its menu. Numbered rows are the songs of one album, so they stay a
/// plain list and only take the swipes.
class SongListItem extends ConsumerWidget {
  final Song song;
  final bool? isPlaying;
  final VoidCallback onTap;
  final bool showMenu;
  final String? heroTagPrefix;
  final String? playlistId;

  /// The list this row sits in, for select all and range selection.
  final List<Song>? selectionScope;

  /// For pages coloured by their own cover. Defaults to the app's accent.
  final Color? accent;

  /// Replaces the artist line, for lists where the artist is a given.
  final String? subtitle;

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
    this.accent,
    this.subtitle,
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
        )));
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final isSelectionMode =
        ref.watch(selectionProvider.select((s) => s.isSelectionMode));
    final isSelected = ref
        .watch(selectionProvider.select((s) => s.contains(this.song.filename)));
    final accent = this.accent ?? AppTokens.accentOf(context, ref);

    final isSuggestLess = ref.watch(
      userDataProvider.select((data) => data.isSuggestLess(song.filename)),
    );

    // Unique per list so the same song in two lists does not collide.
    final heroTag = heroTagPrefix != null
        ? '${heroTagPrefix}_${song.filename}'
        : 'list_art_${song.filename}_${key.toString()}';

    final bool banded = trackNumber == null;
    final AppPalette palette = context.palette;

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
          banded: banded,
          endInset: endInset,
          // The band already carries the accent, so the title stays bright.
          accent: banded ? palette.ink : accent,
          isActive: effectiveIsPlaying,
          isSelected: isSelected,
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
            orElse: openMenu,
          ),
          leading: trackNumber != null
              ? _TrackNumber(
                  number: trackNumber!,
                  accent: accent,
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
          tall: banded,
          dense: !banded,
          subtitleWidget: !banded && subtitle == null
              ? null
              : _SongMeta(
                  song: song,
                  lead: subtitle ?? song.artist,
                  showFacts: banded,
                  showDuration: settings.showSongDuration,
                ),
          trailing: !showMenu && !isSelectionMode
              ? null
              : SelectionTrailing(
                  selecting: isSelectionMode,
                  selected: isSelected,
                  child: !showMenu
                      ? null
                      : banded
                          ? _Actions(
                              song: song,
                              heartColor:
                                  effectiveIsPlaying ? palette.ink : accent,
                              onMenu: openMenu,
                            )
                          : _NumberedActions(song: song, accent: accent),
                ),
        );

        return Padding(
          padding: banded
              ? const EdgeInsets.only(bottom: AppTokens.s1)
              : EdgeInsets.zero,
          child: SwipeBand(
            enabled: !isSelectionMode && showMenu,
            showsFill: banded,
            fill: accent.withValues(
              alpha: banded && (effectiveIsPlaying || isSelected)
                  ? AppTokens.bandActiveAlpha
                  : AppTokens.bandAlpha,
            ),
            startAction: SwipeBandAction(
              icon: AppIcons.queue,
              label: context.l10n.playerPaneQueue,
              color: accent,
              foreground: palette.onInk,
              onCommit: () =>
                  unawaited(songActionAddToQueue(context, ref, song)),
            ),
            endAction: SwipeBandAction(
              icon: AppIcons.more,
              label: context.l10n.songSwipeMenu,
              color: palette.panel,
              foreground: palette.ink,
              onCommit: openMenu,
            ),
            child: banded
                ? row
                : Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.gutter - AppTokens.s3,
                    ),
                    child: row,
                  ),
          ),
        );
      },
    ));
  }
}

/// Who it is by and, under that, how often it was played, its year and length.
class _SongMeta extends StatelessWidget {
  final Song song;
  final String lead;
  final bool showFacts;
  final bool showDuration;

  const _SongMeta({
    required this.song,
    required this.lead,
    required this.showFacts,
    required this.showDuration,
  });

  static const double _glyph = 12;

  @override
  Widget build(BuildContext context) {
    final Widget who = Text.rich(
      TextSpan(
        text: lead,
        children: [
          if (song.isRemote && !song.isAvailable)
            TextSpan(
              text: '  \u00b7  ${context.l10n.onlineUnavailable}',
              style: const TextStyle(color: AppTokens.danger),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (!showFacts) return who;

    final double? epoch = song.songDateEpochSec;
    final int? year = epoch == null || epoch <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch((epoch * 1000).round()).year;
    final bool hasLength = (song.duration?.inSeconds ?? 0) > 0;
    final String rest = [
      if (year != null) '$year',
      if (showDuration && hasLength) DurationFormatter.format(song.duration),
    ].map((fact) => '  \u00b7  $fact').join();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        who,
        const SizedBox(height: AppTokens.s1),
        Row(
          children: [
            AppIcon(
              AppIcons.play,
              size: _glyph,
              color: AppTokens.fgSecondary,
            ),
            const SizedBox(width: AppTokens.s1),
            Flexible(
              child: Text.rich(
                TextSpan(
                  text: '${song.playCount}',
                  children: [
                    TextSpan(
                      text: rest,
                      style: const TextStyle(color: AppTokens.fgTertiary),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTokens.meta(context).copyWith(
                  color: AppTokens.fgSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _TrackNumber extends StatelessWidget {
  final int number;
  final Color accent;
  final bool isCurrent;
  final AudioPlayerManager audioManager;
  final VisualizerMode visualizerMode;

  const _TrackNumber({
    required this.number,
    required this.accent,
    required this.isCurrent,
    required this.audioManager,
    required this.visualizerMode,
  });

  static const double _width = 26;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _width,
      child: Center(
        child: isCurrent && visualizerMode != VisualizerMode.off
            ? ValueListenableBuilder<bool>(
                valueListenable: audioManager.playingNotifier,
                builder: (context, playing, _) => AudioVisualizer(
                  color: accent,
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
                  color: isCurrent ? accent : null,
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

class _Actions extends StatelessWidget {
  final Song song;
  final Color heartColor;
  final VoidCallback onMenu;

  const _Actions({
    required this.song,
    required this.heartColor,
    required this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FavoriteHeartButton(
          filename: song.filename,
          title: song.title,
          song: song,
          accent: heartColor,
          inactiveColor: AppTokens.fgTertiary,
          iconSize: 24,
          boxSize: 44,
          solid: true,
        ),
        IconButton(
          iconSize: 20,
          visualDensity: VisualDensity.compact,
          tooltip: context.l10n.songMenuTitle,
          icon: const AppIcon(
            AppIcons.moreVert,
            color: AppTokens.fgSecondary,
          ),
          onPressed: onMenu,
        ),
      ],
    );
  }
}

/// Numbered rows keep the menu on a swipe or a hold.
class _NumberedActions extends ConsumerWidget {
  final Song song;
  final Color accent;

  const _NumberedActions({required this.song, required this.accent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isFavorite = ref.watch(
      userDataProvider.select((data) => data.isFavorite(song.filename)),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isFavorite)
          PopIcon(
            isActive: true,
            activeColor: accent,
            inactiveColor: AppTokens.fgTertiary,
            size: 18,
            onTap: () => ref.read(userDataProvider.notifier).toggleFavorite(
                  song.filename,
                  remoteSong: song,
                ),
          ),
        if ((song.duration?.inSeconds ?? 0) > 0)
          Padding(
            padding: const EdgeInsets.only(left: AppTokens.s1),
            child: Text(
              DurationFormatter.format(song.duration),
              style: AppTokens.rowSubtitle(context).copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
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
