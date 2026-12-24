import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/search_filter.dart';
import '../../l10n/l10n.dart';
import '../../providers/search_provider.dart';
import '../components/app_chip.dart';
import '../tokens/app_tokens.dart';

/// Widget displaying filter chips for search filtering
class SearchFilterChips extends ConsumerWidget {
  const SearchFilterChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filterState = ref.watch(searchFilterProvider);
    final notifier = ref.read(searchFilterProvider.notifier);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.gutter),
      child: Row(
        children: [
          AppChip(
            label: context.l10n.libraryAll,
            selected: filterState.all,
            onTap: () => notifier.selectFilter(SearchFilterType.all),
          ),
          const SizedBox(width: AppTokens.s2),
          AppChip(
            label: context.l10n.gradientDetailSongs,
            selected: filterState.songs,
            onTap: () => notifier.toggleFilter(SearchFilterType.songs),
          ),
          const SizedBox(width: AppTokens.s2),
          AppChip(
            label: context.l10n.searchFilterArtists,
            selected: filterState.artists,
            onTap: () => notifier.toggleFilter(SearchFilterType.artists),
          ),
          const SizedBox(width: AppTokens.s2),
          AppChip(
            label: context.l10n.gradientDetailAlbums,
            selected: filterState.albums,
            onTap: () => notifier.toggleFilter(SearchFilterType.albums),
          ),
          const SizedBox(width: AppTokens.s2),
          AppChip(
            label: context.l10n.playlistsTitle,
            selected: filterState.playlists,
            onTap: () => notifier.toggleFilter(SearchFilterType.playlists),
          ),
          const SizedBox(width: AppTokens.s2),
          AppChip(
            label: context.l10n.settingsPageLyricsTitle,
            selected: filterState.lyrics,
            onTap: () => notifier.toggleFilter(SearchFilterType.lyrics),
          ),
        ],
      ),
    );
  }
}
