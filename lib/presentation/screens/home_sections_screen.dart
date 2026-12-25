import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../models/home_section.dart';
import '../../providers/settings_provider.dart';
import '../components/ambient_scaffold.dart';
import '../components/app_icon.dart';
import '../components/app_list_row.dart';
import '../components/app_screen_header.dart';
import '../components/app_settings.dart';
import '../motion/motion.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_palette.dart';
import '../tokens/app_tokens.dart';

/// Arranges what Home shows.
class HomeSectionsScreen extends ConsumerWidget {
  const HomeSectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final shown = ref.watch(settingsProvider.select((s) => s.homeSections));
    final hidden = [
      for (final section in HomeSection.values)
        if (!shown.contains(section)) section,
    ];
    final movable = [
      for (final section in shown)
        if (section != HomeSection.library) section,
    ];

    void save(List<HomeSection> sections) {
      MotionHaptics.selection();
      ref.read(settingsProvider.notifier).setHomeSections(sections);
    }

    Widget shownRow(HomeSection section, {int? index}) => _SectionRow(
          key: ValueKey(section),
          section: section,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: l10n.queueActionRemove,
                icon: const AppIcon(AppIcons.minus),
                // Home with nothing on it has no way back.
                onPressed: shown.length == 1
                    ? null
                    : () => save([...shown]..remove(section)),
              ),
              if (index == null)
                const SizedBox(width: _handleWidth)
              else
                ReorderableDragStartListener(
                  index: index,
                  child: const SizedBox(
                    width: _handleWidth,
                    height: _handleWidth,
                    child: Center(child: AppIcon(AppIcons.dragHandle)),
                  ),
                ),
            ],
          ),
        );

    return AmbientScaffold(
      appBar: AppTopBar(
        title: l10n.homeSettingsGroupHome,
        actions: [
          TextButton(
            onPressed: () => save(HomeSection.defaults),
            child: Text(l10n.shuffleReset),
          ),
        ],
      ),
      body: AppSettingsList(
        children: [
          AppSettingsGroup(
            label: l10n.homeSectionsShown,
            children: [
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                padding: EdgeInsets.zero,
                proxyDecorator: (child, _, __) => Material(
                  color: context.palette.sheet,
                  borderRadius: AppTokens.brMd,
                  child: child,
                ),
                itemCount: movable.length,
                itemBuilder: (context, index) =>
                    shownRow(movable[index], index: index),
                onReorderItem: (from, to) {
                  final next = [...movable];
                  next.insert(to, next.removeAt(from));
                  save([
                    ...next,
                    if (shown.contains(HomeSection.library))
                      HomeSection.library,
                  ]);
                },
              ),
              if (shown.contains(HomeSection.library))
                shownRow(HomeSection.library),
            ],
          ),
          if (hidden.isNotEmpty)
            AppSettingsGroup(
              label: l10n.homeSectionsHidden,
              children: [
                for (final section in hidden)
                  _SectionRow(
                    key: ValueKey(section),
                    section: section,
                    onTap: () => save([...shown, section]),
                    trailing: IconButton(
                      tooltip: l10n.homeSectionAdd,
                      icon: AppIcon(
                        AppIcons.add,
                        color: context.palette.accent,
                      ),
                      onPressed: () => save([...shown, section]),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  static const double _handleWidth = 44;
}

class _SectionRow extends StatelessWidget {
  final HomeSection section;
  final Widget trailing;
  final VoidCallback? onTap;

  const _SectionRow({
    super.key,
    required this.section,
    required this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (AppIconData icon, String title, String subtitle) = switch (section) {
      HomeSection.keepListening => (
          AppIcons.play,
          l10n.homeKeepListening,
          l10n.homeSectionKeepListeningSubtitle,
        ),
      HomeSection.playedLast => (
          AppIcons.history,
          l10n.homePlayedLast,
          l10n.homeSectionPlayedLastSubtitle,
        ),
      HomeSection.week => (
          AppIcons.album,
          l10n.homeThisWeek,
          l10n.homeSectionWeekSubtitle,
        ),
      HomeSection.earlier => (
          AppIcons.clock,
          l10n.homeEarlier,
          l10n.homeSectionEarlierSubtitle,
        ),
      HomeSection.playlists => (
          AppIcons.playlist,
          l10n.playlistsTitle,
          l10n.homeSectionPlaylistsSubtitle,
        ),
      HomeSection.queues => (
          AppIcons.queue,
          l10n.homeRecentQueues,
          l10n.homeSectionQueuesSubtitle,
        ),
      HomeSection.quickPicks => (
          AppIcons.autoAwesome,
          l10n.homeQuickPicks,
          l10n.homeSectionQuickPicksSubtitle,
        ),
      HomeSection.favorites => (
          AppIcons.favorite,
          l10n.libraryFavorites,
          l10n.homeSectionFavoritesSubtitle,
        ),
      HomeSection.artists => (
          AppIcons.person,
          l10n.searchFilterArtists,
          l10n.homeSectionArtistsSubtitle,
        ),
      HomeSection.library => (
          AppIcons.library,
          l10n.libraryTitle,
          l10n.homeSectionLibrarySubtitle,
        ),
    };
    return AppListRow(
      dense: true,
      leading: AppRowIcon(icon: icon, size: 40),
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      onTap: onTap,
    );
  }
}
