/// The blocks Home can show. Saved by name, so renaming one drops it from
/// every arrangement people have made.
enum HomeSection {
  keepListening,
  week,
  playedLast,
  earlier,
  playlists,
  queues,
  quickPicks,
  favorites,
  artists,

  /// Every song. It never ends, so it always comes last.
  library;

  static const String prefsKey = 'home_sections';

  static const List<HomeSection> defaults = [
    keepListening,
    week,
    playedLast,
    earlier,
    playlists,
    library,
  ];

  static List<HomeSection> decode(List<String>? names) {
    if (names == null) return defaults;
    final byName = values.asNameMap();
    final shown = {
      for (final name in names)
        if (byName[name] case final section?) section,
    };
    return shown.isEmpty ? defaults : arrange(shown);
  }

  static List<HomeSection> arrange(Iterable<HomeSection> shown) => [
        ...shown.where((section) => section != library),
        if (shown.contains(library)) library,
      ];
}
