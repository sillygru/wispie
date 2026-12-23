import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../routes/app_page_route.dart';
import '../screens/song_list_screen.dart';
import '../tokens/app_tokens.dart';
import '../widgets/collection_cover.dart';
import 'app_media_card.dart';

/// One cover in a [CoverMosaic].
class MosaicItem {
  final String title;
  final VoidCallback? onTap;

  /// Draws the art. The height differs from the width in the opening block.
  final Widget Function(double width, double height) artwork;

  const MosaicItem({
    required this.title,
    required this.artwork,
    this.onTap,
  });

  /// An album that opens its own page.
  factory MosaicItem.album(
    BuildContext context, {
    required String name,
    required List<Song> songs,
  }) {
    final String title = context.l10n.albumLabel(name);
    return MosaicItem(
      title: title,
      artwork: (width, height) =>
          CollectionCover(songs: songs, size: width, height: height),
      onTap: () => context.pushApp(
        SongListScreen(
          title: title,
          songs: songs,
          isAlbum: true,
          albumName: name,
          artistName: songs.first.artist,
        ),
      ),
    );
  }
}

/// A wall of covers, three to a row. With [featured] the first one takes a two
/// by two block and the next two stack beside it.
class CoverMosaic extends StatelessWidget {
  final List<MosaicItem> items;
  final bool featured;

  /// The opening block only makes sense when its side column is filled.
  static const int _featuredMinimum = 3;
  static const int _columns = 3;
  static const double _gap = AppTokens.s2;

  const CoverMosaic({super.key, required this.items, this.featured = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.gutter),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double tile =
              (constraints.maxWidth - _gap * (_columns - 1)) / _columns;
          final bool lead = featured && items.length >= _featuredMinimum;
          final rest = lead ? items.skip(_featuredMinimum).toList() : items;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (lead) ...[
                _FeaturedRow(items: items, tile: tile, gap: _gap),
                const SizedBox(height: AppTokens.s3),
              ],
              for (var row = 0; row < rest.length; row += _columns) ...[
                if (row > 0) const SizedBox(height: AppTokens.s3),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = row;
                        i < row + _columns && i < rest.length;
                        i++) ...[
                      if (i > row) const SizedBox(width: _gap),
                      _Tile(item: rest[i], width: tile),
                    ],
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _FeaturedRow extends StatelessWidget {
  final List<MosaicItem> items;
  final double tile;
  final double gap;

  const _FeaturedRow({
    required this.items,
    required this.tile,
    required this.gap,
  });

  @override
  Widget build(BuildContext context) {
    final double caption = AppMediaCard.captionHeight(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Tile(
          item: items[0],
          width: tile * 2 + gap,
          // Ends level with the lower of the two beside it.
          height: tile * 2 + caption + AppTokens.s3,
        ),
        SizedBox(width: gap),
        Column(
          children: [
            _Tile(item: items[1], width: tile),
            const SizedBox(height: AppTokens.s3),
            _Tile(item: items[2], width: tile),
          ],
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  final MosaicItem item;
  final double width;
  final double? height;

  const _Tile({required this.item, required this.width, this.height});

  @override
  Widget build(BuildContext context) => AppMediaCard(
        size: width,
        artHeight: height,
        title: item.title,
        artwork: item.artwork(width, height ?? width),
        onTap: item.onTap,
      );
}
