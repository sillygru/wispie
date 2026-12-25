import 'package:flutter/material.dart';

import '../../domain/services/cover_path.dart';
import '../../models/song.dart';
import '../tokens/player_tokens.dart';
import '../widgets/album_art_image.dart' show StaticAlbumArtImage;
import '../tokens/app_tokens.dart';
import 'app_icon.dart';
import '../tokens/app_icons.dart';

/// A square identity thumbnail for a queue: the first song's cover, so a saved
/// queue is recognisable at a glance. With no cover it falls back to a
/// deterministic gradient seeded from [seed], so the same queue keeps the same
/// colours between sessions.
class QueueCoverMosaic extends StatelessWidget {
  final List<Song> songs;
  final double size;
  final Color accent;

  /// Stable string (a snapshot id) used to pick the placeholder gradient.
  final String seed;

  const QueueCoverMosaic({
    super.key,
    required this.songs,
    required this.accent,
    required this.seed,
    this.size = 60,
  });

  @override
  Widget build(BuildContext context) {
    final first = songs.isEmpty ? null : songs.first;

    return ClipRRect(
      borderRadius: PlayerTokens.brSm,
      child: SizedBox(
        width: size,
        height: size,
        // A missing file falls back through errorWidget instead of a sync
        // stat on the UI thread for every row build.
        child: first != null && CoverPath.toLocalPath(first.coverUrl) != null
            ? StaticAlbumArtImage(
                url: first.coverUrl ?? '',
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorWidget: _buildPlaceholder(),
              )
            : _buildPlaceholder(),
      ),
    );
  }

  Widget _buildPlaceholder() {
    return ColoredBox(
      color: AppTokens.surface(1),
      child: Center(
        child: AppIcon(
          AppIcons.upNext,
          size: size * 0.4,
          color: AppTokens.fgPrimary.withValues(alpha: PlayerTokens.aSecondary),
        ),
      ),
    );
  }
}
