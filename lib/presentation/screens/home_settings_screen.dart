import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../components/ambient_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/song_swipe_action.dart';
import '../../providers/settings_provider.dart';
import '../components/app_screen_header.dart';
import '../components/app_list_row.dart';
import '../components/app_settings.dart';
import '../components/song_swipe.dart';
import '../routes/app_page_route.dart';
import 'home_sections_screen.dart';
import 'quick_actions_settings_screen.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';

class HomeSettingsScreen extends ConsumerStatefulWidget {
  /// Row to reveal when opened from settings search.
  final String? highlightId;

  /// When true, renders content only for the wide master-detail pane.
  final bool embedded;

  const HomeSettingsScreen(
      {super.key, this.highlightId, this.embedded = false});

  @override
  ConsumerState<HomeSettingsScreen> createState() => _HomeSettingsScreenState();
}

class _HomeSettingsScreenState extends ConsumerState<HomeSettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    final content = AppSettingsList(
      highlightId: widget.highlightId,
      children: [
        AppSettingsGroup(
          label: l10n.homeSettingsGroupLists,
          icon: AppIcons.viewList,
          children: [
            AppSettingsTile(
              icon: AppIcons.home,
              searchId: 'appearance.home_sections',
              title: l10n.homeSettingsGroupHome,
              subtitle: l10n.homeSectionsSubtitle,
              onTap: () => context.pushApp(const HomeSectionsScreen()),
            ),
            AppSettingsSwitch(
              icon: AppIcons.timer,
              searchId: 'appearance.song_duration',
              title: l10n.settingsSearchSongDurationTitle,
              subtitle: l10n.settingsSearchSongDurationSubtitle,
              value: settings.showSongDuration,
              onChanged: notifier.setShowSongDuration,
            ),
            _SwipeActionRow(
              id: 'appearance.swipe_right',
              icon: AppIcons.arrowForward,
              title: l10n.settingsSwipeRightTitle,
              subtitle: l10n.settingsSwipeRightSubtitle,
              value: settings.swipeRightAction,
              onChanged: notifier.setSwipeRightAction,
            ),
            _SwipeActionRow(
              id: 'appearance.swipe_left',
              icon: AppIcons.arrowBack,
              title: l10n.settingsSwipeLeftTitle,
              subtitle: l10n.settingsSwipeLeftSubtitle,
              value: settings.swipeLeftAction,
              onChanged: notifier.setSwipeLeftAction,
            ),
            AppSettingsSwitch(
              icon: AppIcons.swapVert,
              searchId: 'appearance.auto_hide_bars',
              title: l10n.settingsSearchAutoHideBarsTitle,
              subtitle: l10n.homeSettingsAutoHideBarsSubtitle,
              value: settings.autoHideBottomBarOnScroll,
              onChanged: notifier.setAutoHideBottomBarOnScroll,
            ),
            AppSettingsTile(
              icon: AppIcons.flashOn,
              searchId: 'appearance.quick_actions',
              title: l10n.quickActionsTitle,
              subtitle: l10n.settingsSearchQuickActionsSubtitle,
              onTap: () => context.pushApp(const QuickActionsSettingsScreen()),
            ),
          ],
        ),
      ],
    );
    if (widget.embedded) return content;
    return AmbientScaffold(
      appBar: AppTopBar(title: l10n.settingsPageHomeNavigationTitle),
      body: content,
    );
  }
}

class _SwipeActionRow extends StatelessWidget {
  final String id;
  final AppIconData icon;
  final String title;
  final String subtitle;
  final SongSwipeAction value;
  final ValueChanged<SongSwipeAction> onChanged;

  const _SwipeActionRow({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => AppSettingsAnchor(
        id: id,
        child: AppListRow(
          dense: true,
          leading: AppRowIcon(
            icon: icon,
            color: Theme.of(context).colorScheme.primary,
            size: 40,
          ),
          title: title,
          subtitle: subtitle,
          trailing: DropdownButton<SongSwipeAction>(
            value: value,
            underline: const SizedBox.shrink(),
            borderRadius: AppTokens.brMd,
            onChanged: (action) {
              if (action != null) onChanged(action);
            },
            items: [
              for (final action in SongSwipeAction.values)
                DropdownMenuItem(
                  value: action,
                  child: Text(action.title(context.l10n)),
                ),
            ],
          ),
        ),
      );
}
