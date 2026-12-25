import 'package:flutter/material.dart';

import '../../models/song.dart';
import '../../services/library_logic.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import 'album_art_image.dart';

/// The fallback cover for an album, artist, playlist or folder.
class CollectionCover extends StatefulWidget {
  final List<Song> songs;
  final double size;

  /// Defaults to [size]. The artwork is cropped to fill.
  final double? height;

  /// Optional live counts, falling back to each song's `playCount` snapshot.
  final Map<String, int>? playCounts;

  final double radius;

  /// Four covers in a square when the songs come from enough albums.
  final bool mosaic;

  const CollectionCover({
    super.key,
    required this.songs,
    this.size = AppTokens.artSize,
    this.height,
    this.playCounts,
    this.radius = AppTokens.rSm,
    this.mosaic = false,
  });

  @override
  State<CollectionCover> createState() => _CollectionCoverState();
}

class _CollectionCoverState extends State<CollectionCover> {
  String? _cover;
  List<String> _tiles = const [];

  @override
  void initState() {
    super.initState();
    _selectCover();
  }

  @override
  void didUpdateWidget(covariant CollectionCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.songs, widget.songs) ||
        !identical(oldWidget.playCounts, widget.playCounts)) {
      _selectCover();
    }
  }

  void _selectCover() {
    _cover = LibraryLogic.pickCoverSong(
      widget.songs,
      playCounts: widget.playCounts,
    )?.coverUrl?.trim();
    if (widget.mosaic) _tiles = _tilesOf(widget.songs);
  }

  static List<String> _tilesOf(List<Song> songs) {
    final byAlbum = <String, String>{};
    for (final song in songs) {
      final url = song.coverUrl?.trim() ?? '';
      if (url.isEmpty) continue;
      byAlbum.putIfAbsent('${song.album}|${song.artist}', () => url);
      if (byAlbum.length == 4) break;
    }
    return byAlbum.length == 4 ? byAlbum.values.toList() : const [];
  }

  Widget _tile(String url, double size) => AlbumArtImage(
        url: url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        memCacheWidth: (size * 2).toInt(),
      );

  @override
  Widget build(BuildContext context) {
    final cover = _cover;

    if (cover == null || cover.isEmpty) {
      return Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: AppTokens.surface(2),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
        child: AppIcon(
          AppIcons.musicNote,
          size: widget.size * 0.5,
          color: AppTokens.fgTertiary,
        ),
      );
    }

    if (_tiles.length == 4) {
      final double half = widget.size / 2;
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: SizedBox.square(
          dimension: widget.size,
          child: Column(
            children: [
              Row(children: [_tile(_tiles[0], half), _tile(_tiles[1], half)]),
              Row(children: [_tile(_tiles[2], half), _tile(_tiles[3], half)]),
            ],
          ),
        ),
      );
    }

    final size = widget.size.isFinite ? widget.size : null;
    final memCache = size == null ? null : (size * 2).toInt();

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: AlbumArtImage(
        url: cover,
        width: size,
        height: widget.height ?? size,
        fit: BoxFit.cover,
        memCacheWidth: memCache,
        memCacheHeight: memCache,
      ),
    );
  }
}
