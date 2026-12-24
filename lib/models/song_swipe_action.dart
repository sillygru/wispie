/// What pulling a song row to one side does.
enum SongSwipeAction {
  playNext,
  addToQueue,
  toggleFavorite,
  addToPlaylist,
  menu,
  none;

  /// Falls back when nothing, or something this version lacks, was saved.
  static SongSwipeAction parse(String? name, SongSwipeAction fallback) =>
      values.asNameMap()[name] ?? fallback;
}
