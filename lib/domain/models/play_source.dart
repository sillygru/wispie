/// Where a play came from. Stored in `playevent.source`; rows written before
/// schema v2 have no source and parse to null.
enum PlaySource {
  manual('manual'),
  shuffle('shuffle'),
  queued('queued'),
  linear('linear');

  const PlaySource(this.dbValue);

  final String dbValue;

  static PlaySource? parse(String? value) {
    if (value == null) return null;
    for (final s in PlaySource.values) {
      if (s.dbValue == value) return s;
    }
    return null;
  }
}

/// The surface a song was started or queued from. Stored in `playevent.origin`
/// and mirrored by `origin::code` in `rust/wispie_core/src/taste_listen.rs`.
enum PlayOrigin {
  library('library', 1),
  search('search', 2),
  album('album', 3),
  artist('artist', 4),
  playlist('playlist', 5),
  folder('folder', 6),
  home('home', 7),
  history('history', 8),
  queue('queue', 9),
  playNext('play_next', 10),
  addToQueue('add_to_queue', 11),
  online('online', 12),
  openWith('open_with', 13),
  genre('genre', 14),
  mix('mix', 15);

  const PlayOrigin(this.dbValue, this.code);

  final String dbValue;
  final int code;

  static PlayOrigin? parse(String? value) {
    for (final origin in values) {
      if (origin.dbValue == value) return origin;
    }
    return null;
  }
}

/// How a listen began. Stored in `playevent.entry`.
enum PlayEntry {
  /// Picked from a list.
  tap('tap', 1),

  /// The previous song ended and this one followed.
  auto('auto', 2),

  /// Reached by pressing next.
  next('next', 3),

  /// Reached by pressing previous.
  previous('previous', 4),

  /// Tapped inside the queue.
  jump('jump', 5),

  /// Picked back up from the last app session.
  restore('restore', 6),

  /// Looped onto itself.
  repeat('repeat', 7);

  const PlayEntry(this.dbValue, this.code);

  final String dbValue;
  final int code;

  static PlayEntry? parse(String? value) {
    for (final entry in values) {
      if (entry.dbValue == value) return entry;
    }
    return null;
  }
}

/// How a listen ended. Stored in `playevent.exit`; null while it is open or
/// when the app went away mid-song.
enum PlayExit {
  complete('complete', 1),
  next('next', 2),
  previous('previous', 3),
  jump('jump', 4),

  /// Another song was started from outside the queue.
  replace('replace', 5),

  /// Playback stopped: the queue was cleared or emptied.
  stop('stop', 6);

  const PlayExit(this.dbValue, this.code);

  final String dbValue;
  final int code;

  static PlayExit? parse(String? value) {
    for (final exit in values) {
      if (exit.dbValue == value) return exit;
    }
    return null;
  }
}
