import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/play_source.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../providers/sorted_songs_provider.dart';
import '../components/alphabet_rail.dart';
import '../components/app_feedback.dart';
import '../components/library_list_bar.dart';
import '../motion/motion.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import '../widgets/song_list_item.dart';

/// Every song in the library, in the chosen order, with a letter rail whenever
/// that order is alphabetical.
class LibrarySongsTab extends ConsumerStatefulWidget {
  final List<Song> songs;
  final NotificationListenerCallback<ScrollNotification> onScroll;

  const LibrarySongsTab({
    super.key,
    required this.songs,
    required this.onScroll,
  });

  @override
  ConsumerState<LibrarySongsTab> createState() => _LibrarySongsTabState();
}

class _LibrarySongsTabState extends ConsumerState<LibrarySongsTab> {
  /// Sits inside the list, which is how the rail reaches the list's own scroll
  /// position under the page's nested scroll view.
  final GlobalKey _listKey = GlobalKey();

  /// Stays up while a new order is worked out, so the rows move only once.
  List<Song>? _sorted;
  SongSortOrder? _sortedOrder;

  List<Song>? _indexed;
  SongSortOrder? _indexedOrder;
  List<String> _letters = const [];
  List<int> _starts = const [];

  void _index(List<Song> songs, SongSortOrder? order) {
    if (identical(_indexed, songs) && _indexedOrder == order) return;
    _indexed = songs;
    _indexedOrder = order;
    final String Function(Song)? field = switch (order) {
      SongSortOrder.title => (song) => song.title,
      SongSortOrder.artist => (song) => song.artist,
      SongSortOrder.album => (song) => song.album,
      _ => null,
    };
    final letters = <String>[];
    final starts = <int>[];
    if (field != null) {
      for (var i = 0; i < songs.length; i++) {
        final letter = AlphabetRail.letterOf(field(songs[i]));
        if (letters.contains(letter)) continue;
        letters.add(letter);
        starts.add(i);
      }
    }
    _letters = letters;
    _starts = starts;
  }

  void _jumpTo(int letter) {
    final listContext = _listKey.currentContext;
    if (listContext == null) return;
    final position = Scrollable.of(listContext).position;
    final double content = position.maxScrollExtent +
        position.viewportDimension -
        AppTokens.scrollBottomInset;
    final double row = content / _indexed!.length;
    position.jumpTo(
      (_starts[letter] * row).clamp(0.0, position.maxScrollExtent),
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(settingsProvider.select((s) => s.sortOrder));
    final answer = ref.watch(sortedSongsProvider(order));
    if (identical(answer.value?.source, widget.songs)) {
      _sorted = answer.value!.sorted;
      _sortedOrder = order;
    } else if (answer.hasError || widget.songs.isEmpty) {
      _sorted = null;
    }
    final songs = _sorted ?? widget.songs;
    if (songs.isEmpty) {
      return AppEmptyState(
        icon: AppIcons.musicOff,
        title: context.l10n.homeNoSongsTitle,
        message: context.l10n.libraryScanToFillMessage,
      );
    }
    _index(songs, _sorted == null ? order : _sortedOrder);
    final bool hasRail = _letters.length > 2;
    final double railInset = hasRail ? AlphabetRail.width - AppTokens.s2 : 0;
    final audioManager = ref.watch(audioPlayerManagerProvider);

    final list = CustomScrollView(
      physics: const MotionScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.only(
            bottom: AppTokens.scrollBottomInset,
          ),
          // One measured row sets the height of all of them, so a jump lands
          // exactly however large the system text is.
          sliver: SliverPrototypeExtentList.builder(
            key: _listKey,
            prototypeItem: SongListItem(
              song: songs.first,
              heroTagPrefix: 'library_prototype',
              endInset: railInset,
              onTap: () {},
            ),
            itemCount: songs.length,
            itemBuilder: (context, index) {
              final song = songs[index];
              return SongListItem(
                song: song,
                heroTagPrefix: 'library_songs',
                endInset: railInset,
                selectionScope: songs,
                onTap: () => audioManager.playSong(
                  song,
                  contextQueue: songs,
                  origin: PlayOrigin.library,
                ),
              );
            },
          ),
        ),
      ],
    );

    return Column(
      children: [
        LibraryListBar(
          label: context.l10n.libraryTrackCount(songs.length),
          showSort: true,
        ),
        Expanded(
          child: Stack(
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: widget.onScroll,
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(scrollbars: !hasRail),
                  child: list,
                ),
              ),
              if (hasRail)
                Positioned(
                  top: AppTokens.s1,
                  right: 0,
                  bottom: AppTokens.scrollBottomInset,
                  child: AlphabetRail(letters: _letters, onLetter: _jumpTo),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
