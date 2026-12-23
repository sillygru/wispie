import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/settings_provider.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';

class SortMenu extends ConsumerWidget {
  /// Optional local override. When provided, the menu reads and writes this
  /// value instead of the global [settingsProvider] sort — used by screens
  /// like the grouped artist view that default to their own ordering without
  /// polluting every other list in the app.
  final SongSortOrder? sortOrder;
  final ValueChanged<SongSortOrder>? onSelected;

  /// Shows the order in use beside the icon.
  final bool showLabel;

  const SortMenu({
    super.key,
    this.sortOrder,
    this.onSelected,
    this.showLabel = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final effectiveSort =
        sortOrder ?? ref.watch(settingsProvider.select((s) => s.sortOrder));

    return PopupMenuButton<SongSortOrder>(
      icon: showLabel ? null : const AppIcon(AppIcons.sort, size: 20),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(),
      tooltip: context.l10n.sortBy,
      onSelected: (order) {
        final override = onSelected;
        if (override != null) {
          override(order);
        } else {
          ref.read(settingsProvider.notifier).setSortOrder(order);
        }
      },
      itemBuilder: (context) => [
        for (final order in orders)
          CheckedPopupMenuItem(
            value: order,
            checked: order == effectiveSort,
            child: Text(labelOf(context, order)),
          ),
      ],
      child: showLabel
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: AppTokens.s2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    labelOf(context, effectiveSort ?? SongSortOrder.title),
                    style: AppTokens.rowTitle(context).copyWith(fontSize: 14.5),
                  ),
                  const SizedBox(width: AppTokens.s2),
                  const AppIcon(AppIcons.sort, size: AppTokens.iconSm),
                ],
              ),
            )
          : null,
    );
  }

  static const List<SongSortOrder> orders = [
    SongSortOrder.title,
    SongSortOrder.artist,
    SongSortOrder.album,
    SongSortOrder.dateAdded,
    SongSortOrder.songDateOldNew,
    SongSortOrder.songDateNewOld,
    SongSortOrder.playCount,
    SongSortOrder.recentlyPlayed,
    SongSortOrder.recommended,
  ];

  static String labelOf(BuildContext context, SongSortOrder order) =>
      switch (order) {
        SongSortOrder.title => context.l10n.sortTitleAZ,
        SongSortOrder.artist => context.l10n.metadataArtistLabel,
        SongSortOrder.album => context.l10n.metadataAlbumLabel,
        SongSortOrder.dateAdded => context.l10n.sortDateAdded,
        SongSortOrder.songDateOldNew => context.l10n.sortSongDateOldNew,
        SongSortOrder.songDateNewOld => context.l10n.sortSongDateNewOld,
        SongSortOrder.playCount => context.l10n.sortMostPlayed,
        SongSortOrder.recentlyPlayed => context.l10n.sortRecentlyPlayed,
        SongSortOrder.recommended => context.l10n.sortRecommended,
      };
}
