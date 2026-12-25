import 'package:flutter/material.dart';

import '../../models/song.dart';
import '../cover_gradient/gradient_detail_screen.dart';
import '../routes/app_page_route.dart';

/// Any list of songs with a page of its own: an album, an artist, a playlist, a
/// folder or the favorites.
class SongListScreen extends StatelessWidget implements ShellPage {
  final String title;
  final List<Song> songs;
  final String? playlistId;
  final bool isArtist;
  final bool isAlbum;
  final String? artistName;
  final String? albumName;

  const SongListScreen({
    super.key,
    required this.title,
    required this.songs,
    this.playlistId,
    this.isArtist = false,
    this.isAlbum = false,
    this.artistName,
    this.albumName,
  });

  @override
  Widget build(BuildContext context) => GradientDetailScreen(
        title: title,
        songs: songs,
        playlistId: playlistId,
        isArtist: isArtist,
        isAlbum: isAlbum,
        artistName: artistName,
        albumName: albumName,
      );
}
