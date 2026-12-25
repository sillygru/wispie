import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/artist_album_art_provider.dart';
import '../../../providers/insights_provider.dart';
import '../../components/app_list_row.dart';
import '../../tokens/app_tokens.dart';
import '../album_art_image.dart';

/// A row in one of the "most played" lists: a cover, a name and a figure. With
/// a [share] it also draws a bar, so a list of them reads as a chart.
class RankedRow extends StatelessWidget {
  final String name;
  final String? detail;

  /// The figure at the end.
  final String value;
  final int? rank;
  final Widget? leading;

  /// Length of the bar next to the longest one, 0 to 1.
  final double? share;
  final Color accent;

  const RankedRow({
    super.key,
    required this.name,
    required this.value,
    required this.accent,
    this.detail,
    this.rank,
    this.leading,
    this.share,
  });

  @override
  Widget build(BuildContext context) {
    final bool hasDetail = detail != null && detail!.isNotEmpty;
    final double? share = this.share;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s2),
      child: Row(
        children: [
          if (rank != null)
            SizedBox(
              width: AppTokens.s5,
              child: Text('$rank', style: AppTokens.rowSubtitle(context)),
            ),
          if (leading != null) ...[
            leading!,
            const SizedBox(width: AppTokens.s3),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTokens.rowTitle(context),
                          ),
                          if (hasDetail)
                            Text(
                              detail!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTokens.rowSubtitle(context),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppTokens.s3),
                    Text(value, style: AppTokens.rowSubtitle(context)),
                  ],
                ),
                if (share != null) ...[
                  const SizedBox(height: AppTokens.s2),
                  Container(
                    height: AppTokens.chartRowBarHeight,
                    alignment: AlignmentDirectional.centerStart,
                    decoration: BoxDecoration(
                      color: AppTokens.surface(2),
                      borderRadius: AppTokens.brPill,
                    ),
                    child: FractionallySizedBox(
                      // A sliver of a bar still says there was something.
                      widthFactor: share.clamp(0.02, 1.0),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: AppTokens.brPill,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The picture of a ranked song, album or artist.
class RankedArtwork extends ConsumerWidget {
  static const double size = AppTokens.artSize;

  final String? coverUrl;
  final String? filename;
  final String? album;
  final String? artist;

  const RankedArtwork.song({super.key, this.coverUrl, this.filename})
      : album = null,
        artist = null;

  const RankedArtwork.album(String this.album, {super.key, this.artist})
      : coverUrl = null,
        filename = null;

  /// Their photo, or the cover of the song of theirs played most.
  const RankedArtwork.artist(String this.artist, {super.key})
      : album = null,
        coverUrl = null,
        filename = null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (album == null && artist == null) {
      return AppRowArt(child: _cover(coverUrl, filename));
    }
    final covers = ref.watch(rankedCoversProvider);
    if (album != null) {
      final song = covers.albums[(album!, artist ?? '')];
      return AppRowArt(child: _cover(song?.coverUrl, song?.filename));
    }
    final song = covers.artists[artist];
    final Widget cover = _cover(song?.coverUrl, song?.filename);
    final photo = ref.watch(
      artistAlbumArtProvider.select((art) => art.getArtistArt(artist)),
    );
    return AppRowArt(
      child: SizedBox.square(
        dimension: size,
        child: photo == null
            ? cover
            : Image.file(
                File(photo),
                fit: BoxFit.cover,
                cacheWidth: _decode,
                errorBuilder: (_, __, ___) => cover,
              ),
      ),
    );
  }

  static const int _decode = 192;

  Widget _cover(String? url, String? filename) => AlbumArtImage(
        url: url ?? '',
        filename: filename,
        width: size,
        height: size,
        fit: BoxFit.cover,
        memCacheWidth: _decode,
        memCacheHeight: _decode,
      );
}
