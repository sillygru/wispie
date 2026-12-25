import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../routes/app_page_route.dart';
import '../../models/song.dart';
import '../../l10n/l10n.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../components/app_icon.dart';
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
import '../components/press_highlight.dart';
import '../../services/library_logic.dart';
import '../../services/sleep_timer_service.dart';

/// The slide-out navigation panel.
///
/// Three groups spread over the whole height. Only a short screen scrolls.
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

  /// Opens the library tab itself rather than a second copy of it.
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

  /// Folders at the top of the library. Asked for only once the menu shows.
  int? _folderCount() {
    if (!TickerMode.valuesOf(context).enabled) return null;
    final root = ref.watch(libraryRootPathProvider).value;
    final songs = ref.watch(songsProvider).value;
    if (root == null || songs == null) return null;
    return LibraryLogic.getFolderContent(
      allSongs: songs,
      currentFullPath: root,
    ).subFolders.length;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final updateAvailable = ref.watch(
      updateCheckProvider.select((state) => state.hasUpdate),
    );
    final youtube = ref.watch(settingsProvider.select((s) => s.youtubeEnabled));
    final (int favorites, int playlists) = ref.watch(
      userDataProvider.select(
        (data) => (
          data.favorites.length,
          data.playlists.where((p) => !p.isRecommendation).length,
        ),
      ),
    );
    final albums = ref.watch(albumMapProvider.select((m) => m.length));
    final artists = ref.watch(artistMapProvider.select((m) => m.length));

    final groups = [
      _Group(l10n.libraryTitle, [
        _Row(
          icon: AppIcons.favoriteSolid,
          color: AppTokens.blush,
          label: l10n.libraryFavorites,
          value: '$favorites',
          onTap: _openFavorites,
        ),
        _Row(
          icon: AppIcons.playlist,
          label: l10n.playlistsTitle,
          value: '$playlists',
          onTap: () => _navigateTo(const PlaylistsScreen()),
        ),
        _Row(
          icon: AppIcons.album,
          label: l10n.gradientDetailAlbums,
          value: '$albums',
          onTap: () => _openLibraryTab(LibraryTab.albums),
        ),
        _Row(
          icon: AppIcons.person,
          label: l10n.searchFilterArtists,
          value: '$artists',
          onTap: () => _openLibraryTab(LibraryTab.artists),
        ),
        _Row(
          icon: AppIcons.folder,
          label: l10n.libraryFoldersTab,
          value: '${_folderCount() ?? ''}',
          onTap: () => _openLibraryTab(LibraryTab.folders),
        ),
        if (youtube)
          _Row(
            icon: AppIcons.youtube,
            label: l10n.onlineTab,
            onTap: () => _openLibraryTab(LibraryTab.youtube),
          ),
      ]),
      _Group(l10n.drawerGroupHistory, [
        _Row(
          icon: AppIcons.analytics,
          label: l10n.statsTitle,
          onTap: () => _navigateTo(const StatsScreen()),
        ),
        _Row(
          icon: AppIcons.history,
          label: l10n.playHistoryTitle,
          onTap: () => _navigateTo(const PlayHistoryScreen()),
        ),
        _Row(
          icon: AppIcons.sessions,
          label: l10n.sessionHistoryTitle,
          onTap: () => _navigateTo(const SessionHistoryScreen()),
        ),
        _Row(
          icon: AppIcons.queue,
          label: l10n.drawerQueueHistory,
          onTap: _openQueueHistory,
        ),
      ]),
      _Group(l10n.drawerGroupApp, [
        ListenableBuilder(
          listenable: SleepTimerService.instance,
          builder: (context, _) => _Row(
            icon: AppIcons.bedtime,
            label: l10n.sleepTimerTitle,
            value: SleepTimerService.instance.isActive
                ? l10n.drawerSleepOn
                : l10n.drawerSleepOff,
            onTap: () => _navigateTo(const SleepTimerScreen()),
          ),
        ),
        _Row(
          icon: AppIcons.cog,
          label: l10n.settingsTitle,
          badge: updateAvailable,
          onTap: () => _navigateTo(const SettingsScreen()),
        ),
      ]),
    ];

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.gutter,
              AppTokens.s3,
              AppTokens.gutter,
              AppTokens.s3,
            ),
            child: Text(l10n.appName, style: AppTokens.screenTitle(context)),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: AppTokens.s2),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: groups,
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
}

class _Group extends StatelessWidget {
  final String label;
  final List<Widget> rows;

  const _Group(this.label, this.rows);

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.gutter,
              AppTokens.s2,
              AppTokens.gutter,
              AppTokens.s1,
            ),
            child: Text(label, style: AppTokens.sectionLabel(context)),
          ),
          ...rows,
        ],
      );
}

class _Row extends StatelessWidget {
  final AppIconData icon;
  final Color? color;
  final String label;

  /// A count or a state at the end of the row.
  final String value;
  final bool badge;
  final VoidCallback onTap;

  const _Row({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.value = '',
    this.badge = false,
  });

  static const double _height = 50;

  @override
  Widget build(BuildContext context) => PressHighlight(
        onTap: onTap,
        borderRadius: AppTokens.brMd,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _height),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.gutter),
            child: Row(
              children: [
                Badge(
                  isLabelVisible: badge,
                  smallSize: AppTokens.s2,
                  backgroundColor: AppTokens.blush,
                  child: AppIcon(
                    icon,
                    size: AppTokens.iconMd + 1,
                    color: color ?? AppTokens.fgPrimary,
                  ),
                ),
                const SizedBox(width: AppTokens.s4),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTokens.rowTitle(context),
                  ),
                ),
                if (value.isNotEmpty)
                  Text(value, style: AppTokens.rowSubtitle(context)),
              ],
            ),
          ),
        ),
      );
}
