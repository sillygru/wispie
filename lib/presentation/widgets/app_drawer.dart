import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../routes/app_page_route.dart';
import '../../models/song.dart';
import '../../l10n/l10n.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../components/app_icon.dart';
import '../components/pressable.dart';
import '../player_panel/player_panel.dart';
import '../screens/play_history_screen.dart';
import '../screens/playlists_screen.dart';
import '../screens/session_history_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/sleep_timer_screen.dart';
import '../screens/song_list_screen.dart';
import '../screens/stats_screen.dart';
import '../screens/unified_player_screen.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';

/// The slide-out navigation panel.
///
/// The buttons share out the whole height in three joined blocks, so all of it
/// can be reached without scrolling.
class AppDrawer extends ConsumerStatefulWidget {
  final Future<void> Function() onClose;

  final double width;

  const AppDrawer({
    super.key,
    required this.onClose,
    required this.width,
  });

  @override
  ConsumerState<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends ConsumerState<AppDrawer> {
  Future<void> _closeDrawer() async {
    await widget.onClose();
  }

  void _navigateTo(Widget screen) {
    _closeDrawer().then((_) {
      if (mounted) {
        Navigator.push(
          context,
          AppPageRoute(builder: (_) => screen),
        );
      }
    });
  }

  /// Queue history lives inside the unified player's Queue pane, so this opens
  /// the player straight onto that segment rather than a standalone screen.
  void _openQueueHistory() {
    _closeDrawer().then((_) {
      if (!mounted) return;
      PlayerPanel.open(
        initialPane: PlayerPane.queue,
        queueShowsHistory: true,
      );
    });
  }

  /// Jump to the Library bottom-nav tab on Artists / Albums instead of pushing
  /// a second LibraryScreen that lacks the shell chrome.
  void _openLibraryTab(LibraryTab tab) {
    _closeDrawer().then((_) {
      if (!mounted) return;
      ref.read(libraryNavigationProvider.notifier).openTab(tab);
    });
  }

  Future<void> _openFavorites() async {
    final title = context.l10n.libraryFavorites;
    final songs = await ref.read(songsProvider.future);
    if (!mounted) return;
    final userData = ref.read(userDataProvider);
    final songsByFilename = {
      for (final song in songs) song.filename: song,
      ...userData.remoteSongs,
    };
    _navigateTo(SongListScreen(
      title: title,
      songs: userData.favorites
          .map((filename) => songsByFilename[filename])
          .whereType<Song>()
          .toList(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTokens.accentOf(context, ref);
    final updateAvailable = ref.watch(
      updateCheckProvider.select((state) => state.hasUpdate),
    );
    final l10n = context.l10n;
    final drawerWidth = widget.width;
    final iconSize = (drawerWidth * 0.1).clamp(20.0, 26.0);
    final headerIconSize = (drawerWidth * 0.17).clamp(24.0, 40.0);
    final textFontSize = (drawerWidth * 0.078).clamp(13.0, 16.0);
    final headerFontSize = (drawerWidth * 0.11).clamp(16.0, 24.0);

    final blocks = <List<_Destination>>[
      [
        _Destination(AppIcons.favorite, l10n.libraryFavorites, _openFavorites),
        _Destination(AppIcons.queue, l10n.playlistsTitle,
            () => _navigateTo(const PlaylistsScreen())),
        _Destination(AppIcons.album, l10n.gradientDetailAlbums,
            () => _openLibraryTab(LibraryTab.albums)),
        _Destination(AppIcons.person, l10n.searchFilterArtists,
            () => _openLibraryTab(LibraryTab.artists)),
      ],
      [
        _Destination(AppIcons.analytics, l10n.statsTitle,
            () => _navigateTo(const StatsScreen())),
        _Destination(AppIcons.clock, l10n.playHistoryTitle,
            () => _navigateTo(const PlayHistoryScreen())),
        _Destination(AppIcons.library, l10n.sessionHistoryTitle,
            () => _navigateTo(const SessionHistoryScreen())),
        _Destination(
            AppIcons.queue, l10n.drawerQueueHistory, _openQueueHistory),
      ],
      [
        _Destination(AppIcons.bedtime, l10n.sleepTimerTitle,
            () => _navigateTo(const SleepTimerScreen())),
        _Destination(AppIcons.settings, l10n.settingsTitle,
            () => _navigateTo(const SettingsScreen()),
            badge: updateAvailable),
      ],
    ];
    final int count = blocks.fold(0, (sum, block) => sum + block.length);
    // A finger still needs this much, so a short screen scrolls instead.
    final double least =
        MediaQuery.textScalerOf(context).scale(textFontSize) + AppTokens.s5;

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(
            context,
            accent,
            iconSize: headerIconSize,
            fontSize: headerFontSize,
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: SizedBox(
                  height: math.max(
                    constraints.maxHeight,
                    count * (least + _gap) +
                        blocks.length * AppTokens.s3 +
                        AppTokens.s3,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppTokens.s3),
                    child: Column(
                      spacing: AppTokens.s3,
                      children: [
                        for (final block in blocks)
                          Expanded(
                            flex: block.length,
                            child: Column(
                              spacing: _gap,
                              children: [
                                for (final (i, destination) in block.indexed)
                                  Expanded(
                                    child: _NavButton(
                                      destination: destination,
                                      first: i == 0,
                                      last: i == block.length - 1,
                                      iconSize: iconSize,
                                      fontSize: textFontSize,
                                      accent: accent,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Between the buttons of a block.
  static const double _gap = 2;

  Widget _buildHeader(
    BuildContext context,
    Color accent, {
    required double iconSize,
    required double fontSize,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.s3,
        AppTokens.s3,
        AppTokens.s2,
        AppTokens.s2,
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: AppTokens.brSm,
            child: SizedBox(
              width: iconSize,
              height: iconSize,
              child: Image.asset(
                ref.watch(settingsProvider).appIconStyle.previewAsset,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Container(
                  color: accent.withValues(alpha: AppTokens.accentWashAlpha),
                  child: AppIcon(
                    AppIcons.musicNote,
                    color: accent,
                    size: iconSize * 0.5,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppTokens.s2),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                context.l10n.appName,
                style:
                    AppTokens.paneTitle(context).copyWith(fontSize: fontSize),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Destination {
  final AppIconData icon;
  final String label;
  final VoidCallback onTap;
  final bool badge;

  const _Destination(this.icon, this.label, this.onTap, {this.badge = false});
}

/// One button of a block. Buttons of a block share its outer corners.
class _NavButton extends StatelessWidget {
  final _Destination destination;
  final bool first;
  final bool last;
  final double iconSize;
  final double fontSize;
  final Color accent;

  const _NavButton({
    required this.destination,
    required this.first,
    required this.last,
    required this.iconSize,
    required this.fontSize,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    Radius corner(bool outer) =>
        Radius.circular(outer ? AppTokens.s4 : AppTokens.s1);
    return Pressable(
      onTap: destination.onTap,
      haptic: PressHaptic.selection,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.s3 + 2),
        decoration: BoxDecoration(
          color: AppTokens.surface(2),
          borderRadius:
              BorderRadius.vertical(top: corner(first), bottom: corner(last)),
        ),
        child: Row(
          children: [
            Badge(
              isLabelVisible: destination.badge,
              smallSize: AppTokens.s2,
              backgroundColor: AppTokens.danger,
              child: AppIcon(destination.icon, size: iconSize, color: accent),
            ),
            const SizedBox(width: AppTokens.s3),
            Expanded(
              child: Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTokens.rowTitle(context).copyWith(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
