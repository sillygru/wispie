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
import '../motion/motion.dart';
import '../tokens/app_icons.dart';

/// Hosts the selection bar in a screen's bottom slot. [idle] (the dock, a
/// mini player) stays mounted and steps aside while the bar rises over it, so
/// entering and leaving selection is one motion instead of a swap.
class SelectionBarSlot extends ConsumerStatefulWidget {
  final Widget? idle;

  const SelectionBarSlot({super.key, this.idle});

  @override
  ConsumerState<SelectionBarSlot> createState() => _SelectionBarSlotState();
}

class _SelectionBarSlotState extends ConsumerState<SelectionBarSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppTokens.dBase,
    reverseDuration: AppTokens.dFast,
    value: ref.read(selectionProvider).isSelectionMode ? 1 : 0,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: AppTokens.cEmphasizedDecel,
    reverseCurve: AppTokens.cEmphasizedAccel,
  );
  late final Animation<Offset> _barSlide = Tween<Offset>(
    begin: const Offset(0, 1),
    end: Offset.zero,
  ).animate(_curve);
  late final Animation<Offset> _idleSlide = Tween<Offset>(
    begin: Offset.zero,
    end: const Offset(0, 0.35),
  ).animate(_curve);
  late final Animation<double> _idleFade = ReverseAnimation(_curve);

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _sync(bool selecting) {
    if (MotionPolicy.read(context).reduceMotion) {
      _controller.value = selecting ? 1 : 0;
      return;
    }
    selecting ? _controller.forward() : _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final selecting =
        ref.watch(selectionProvider.select((s) => s.isSelectionMode));
    ref.listen<bool>(
      selectionProvider.select((s) => s.isSelectionMode),
      (_, next) => _sync(next),
    );
    final showBar = selecting || !_controller.isDismissed;
    final idleHidden = _controller.isCompleted;
    final idle = widget.idle;

    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        if (idle != null)
          IgnorePointer(
            ignoring: selecting,
            child: ExcludeFocus(
              excluding: selecting,
              child: TickerMode(
                enabled: !idleHidden,
                child: SlideTransition(
                  position: _idleSlide,
                  child: FadeTransition(opacity: _idleFade, child: idle),
                ),
              ),
            ),
          ),
        if (showBar)
          IgnorePointer(
            ignoring: !selecting,
            child: SlideTransition(
              position: _barSlide,
              child: FadeTransition(
                opacity: _curve,
                child: const BulkSelectionBar(),
              ),
            ),
          ),
      ],
    );
  }
}

/// Floating action panel for the current multi-selection. Keeps showing the
/// last selection while it animates away, so the exit never flashes empty.
class BulkSelectionBar extends ConsumerStatefulWidget {
  const BulkSelectionBar({super.key});

  @override
  ConsumerState<BulkSelectionBar> createState() => _BulkSelectionBarState();
}

class _BulkSelectionBarState extends ConsumerState<BulkSelectionBar> {
  SelectionState? _last;
  int _previousCount = 0;
  int _countDirection = 1;

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(selectionProvider);
    if (live.isSelectionMode && live.count > 0) {
      if (live.count != (_last?.count ?? 0)) {
        _previousCount = _last?.count ?? 0;
        _countDirection = live.count >= _previousCount ? 1 : -1;
      }
      _last = live;
    }
    final selectionState = _last;
    if (selectionState == null) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final accent = AppTokens.accentOf(context, ref);
    final quickActions =
        ref.watch(settingsProvider.select((s) => s.quickActionConfig));
    final enabledActions = quickActions.enabledActions;
    final actionOrder = quickActions.actionOrder;

    final selectedCount = selectionState.count;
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

    // Select all means the list the selection started in; without one it
    // means the library, which a streamed selection is not part of.
    final notifier = ref.read(selectionProvider.notifier);
    final scope = notifier.scope;
    final List<String>? scopeFilenames = scope != null
        ? [for (final song in scope) song.filename]
        : fileOnly
            ? null
            : [
                for (final song in ref.read(songsProvider).value ?? const [])
                  song.filename,
              ];
    final allSelected = scopeFilenames != null &&
        scopeFilenames.isNotEmpty &&
        scopeFilenames.every(selectionState.selectedFilenames.contains);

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

    final reduce = MotionPolicy.of(context).reduceMotion;
    final titleStyle = AppTokens.paneTitle(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.s3,
          0,
          AppTokens.s3,
          AppTokens.s3,
        ),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: AppTokens.popupMaxWidth),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Color.alphaBlend(
                  accent.withValues(alpha: AppTokens.accentWashAlpha),
                  Color.alphaBlend(
                    AppTokens.surface(2),
                    Theme.of(context).scaffoldBackgroundColor,
                  ),
                ),
                borderRadius: BorderRadius.circular(AppTokens.rLg),
                boxShadow: AppTokens.shadowFloating,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.s1,
                  AppTokens.s1,
                  AppTokens.s3,
                  AppTokens.s2,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          icon: const AppIcon(AppIcons.close),
                          tooltip: l10n.actionDone,
                          onPressed: notifier.exitSelectionMode,
                        ),
                        _AnimatedCount(
                          count: selectedCount,
                          direction: _countDirection,
                          reduceMotion: reduce,
                          style: titleStyle.copyWith(
                            color: accent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: AppTokens.s1),
                        Flexible(
                          child: Text(
                            l10n.bulkSelected,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: titleStyle,
                          ),
                        ),
                        const Spacer(),
                        if (scopeFilenames != null && scopeFilenames.isNotEmpty)
                          _SelectAllPill(
                            label: allSelected
                                ? l10n.bulkSelectNone
                                : l10n.bulkSelectAll,
                            accent: accent,
                            reduceMotion: reduce,
                            onTap: () {
                              MotionHaptics.selection();
                              if (allSelected) {
                                notifier.deselectAll(scopeFilenames);
                              } else {
                                notifier.selectAll(scopeFilenames);
                              }
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.s1),
                    _ActionStrip(buttons: buttons),
                  ],
                ),
              ),
            ),
          ),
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

/// The selected count, rolling up or down as rows are added or removed.
class _AnimatedCount extends StatelessWidget {
  final int count;
  final int direction;
  final bool reduceMotion;
  final TextStyle style;

  const _AnimatedCount({
    required this.count,
    required this.direction,
    required this.reduceMotion,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: reduceMotion ? Duration.zero : AppTokens.dFast,
      switchInCurve: AppTokens.cEmphasizedDecel,
      switchOutCurve: AppTokens.cEmphasizedAccel,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (child, animation) {
        final incoming = child.key == ValueKey<int>(count);
        final double from = incoming ? 0.6 * direction : -0.6 * direction;
        return ClipRect(
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(0, from),
              end: Offset.zero,
            ).animate(animation),
            child: FadeTransition(opacity: animation, child: child),
          ),
        );
      },
      child: Text('$count', key: ValueKey<int>(count), style: style),
    );
  }
}

class _SelectAllPill extends StatelessWidget {
  final String label;
  final Color accent;
  final bool reduceMotion;
  final VoidCallback onTap;

  const _SelectAllPill({
    required this.label,
    required this.accent,
    required this.reduceMotion,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      haptic: PressHaptic.none,
      child: Semantics(
        button: true,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.s3,
            vertical: AppTokens.s2,
          ),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: AppTokens.wellAlpha),
            borderRadius: AppTokens.brPill,
          ),
          child: AnimatedSize(
            duration: reduceMotion ? Duration.zero : AppTokens.dFast,
            curve: AppTokens.cStandard,
            child: AnimatedSwitcher(
              duration: reduceMotion ? Duration.zero : AppTokens.dFast,
              child: Text(
                label,
                key: ValueKey<String>(label),
                style: AppTokens.meta(context).copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lays the actions out evenly when they fit and scrolls them when they do not,
/// so a short action list never bunches up on one side.
class _ActionStrip extends StatelessWidget {
  final List<Widget> buttons;

  const _ActionStrip({required this.buttons});

  static const double _minButtonWidth = 72;

  @override
  Widget build(BuildContext context) {
    if (buttons.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final fits = buttons.length * _minButtonWidth <= constraints.maxWidth;
        if (fits) {
          return Row(
            children: [
              for (final button in buttons) Expanded(child: button),
            ],
          );
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final button in buttons)
                SizedBox(width: _minButtonWidth, child: button),
            ],
          ),
        );
      },
    );
  }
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
    final effectiveColor = color ?? AppTokens.fg(AppTokens.aPrimary);
    final isDisabled = onTap == null;

    return Semantics(
      button: true,
      enabled: !isDisabled,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        haptic: PressHaptic.light,
        child: AnimatedOpacity(
          opacity: isDisabled ? 0.32 : 1,
          duration: AppTokens.dFast,
          curve: AppTokens.cStandard,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppTokens.s1),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppTokens.surface(2),
                    shape: BoxShape.circle,
                  ),
                  child: AppIcon(icon,
                      size: AppTokens.iconMd, color: effectiveColor),
                ),
                const SizedBox(height: AppTokens.s1 + 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTokens.meta(context).copyWith(
                    color: AppTokens.fg(AppTokens.aSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
