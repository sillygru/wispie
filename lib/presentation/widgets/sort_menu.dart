import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/settings_provider.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';
import '../components/app_sheet.dart';

class SortMenu extends ConsumerWidget {
  /// Optional local override. When provided, the menu reads and writes this
  /// value instead of the global [settingsProvider] sort — used by screens
  /// like the grouped artist view that default to their own ordering without
  /// polluting every other list in the app.
  final SongSortOrder? sortOrder;
  final ValueChanged<SongSortOrder>? onSelected;

  const SortMenu({
    super.key,
    this.sortOrder,
    this.onSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final effectiveSort =
        sortOrder ?? ref.watch(settingsProvider.select((s) => s.sortOrder));

    return IconButton(
      icon: const AppIcon(AppIcons.sort),
      tooltip: context.l10n.sortBy,
      onPressed: () => showSheet(
        context,
        current: effectiveSort,
        onSelected: onSelected ??
            (order) => ref.read(settingsProvider.notifier).setSortOrder(order),
      ),
    );
  }

  static void showSheet(
    BuildContext context, {
    required SongSortOrder? current,
    required ValueChanged<SongSortOrder> onSelected,
  }) {
    showAppSheet<void>(
      context,
      title: context.l10n.sortBy,
      builder: (sheetContext) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final order in orders)
              AppSheetAction(
                label: labelOf(context, order),
                trailing:
                    order == current ? const AppIcon(AppIcons.tick) : null,
                onTap: () {
                  Navigator.pop(sheetContext);
                  onSelected(order);
                },
              ),
          ],
        ),
      ),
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
