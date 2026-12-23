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

  /// Four covers in a grid when the songs span that many, for playlists and
  /// folders, where one album cannot stand for the rest.
  final bool collage;

  const CollectionCover({
    super.key,
    required this.songs,
    this.size = AppTokens.artSize,
    this.height,
    this.playCounts,
    this.collage = false,
  });

  @override
  State<CollectionCover> createState() => _CollectionCoverState();
}

class _CollectionCoverState extends State<CollectionCover> {
  static const int _collageCount = 4;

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
        oldWidget.collage != widget.collage ||
        !identical(oldWidget.playCounts, widget.playCounts)) {
      _selectCover();
    }
  }

  void _selectCover() {
    _cover = LibraryLogic.pickCoverSong(
      widget.songs,
      playCounts: widget.playCounts,
    )?.coverUrl?.trim();
    _tiles = widget.collage ? _distinctCovers() : const [];
  }

  List<String> _distinctCovers() {
    final albums = <String>{};
    final covers = <String>[];
    for (final song in widget.songs) {
      final url = song.coverUrl?.trim() ?? '';
      if (url.isEmpty || !albums.add('${song.album}|${song.artist}')) continue;
      covers.add(url);
      if (covers.length == _collageCount) return covers;
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final cover = _cover;

    if (cover == null || cover.isEmpty) {
      return Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: AppTokens.surface(2),
          borderRadius: AppTokens.brSm,
        ),
        child: AppIcon(
          AppIcons.musicNote,
          size: widget.size * 0.5,
          color: AppTokens.fgTertiary,
        ),
      );
    }

    if (_tiles.isNotEmpty) {
      Widget tile(String url) => Expanded(
            child: AlbumArtImage(
              url: url,
              width: double.infinity,
              height: double.infinity,
              fit: BoxFit.cover,
              memCacheWidth: 200,
            ),
          );
      return ClipRRect(
        borderRadius: AppTokens.brSm,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Column(
            children: [
              for (var row = 0; row < _collageCount; row += 2)
                Expanded(
                  child: Row(
                    children: [tile(_tiles[row]), tile(_tiles[row + 1])],
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final size = widget.size.isFinite ? widget.size : null;
    final memCache = size == null ? null : (size * 2).toInt();

    return ClipRRect(
      borderRadius: AppTokens.brSm,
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
