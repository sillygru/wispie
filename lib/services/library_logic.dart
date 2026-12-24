import 'dart:isolate';

import '../models/song.dart';
import '../models/shuffle_config.dart';
import '../domain/services/native_accel.dart';
import '../domain/services/shuffle_selector.dart';
import '../domain/services/smart_weights.dart';
import '../domain/services/song_affinity.dart';
import '../domain/services/taste_model.dart';
import '../providers/user_data_provider.dart';
import 'track_positions.dart';

class LibraryFolderContent {
  final List<String> subFolders;
  final List<Song> immediateSongs;
  final List<Song> allSongsInFolder;
  final Map<String, List<Song>> subFolderSongs;

  LibraryFolderContent({
    required this.subFolders,
    required this.immediateSongs,
    required this.allSongsInFolder,
    required this.subFolderSongs,
  });
}

/// Library view math — folder roots, folder trees, sorting and grouping.
///
/// Rust owns the rules; this class maps `Song` rows in and filenames back out.
class LibraryLogic {
  /// Picks the folder the "Folders" tab should be rooted at.
  ///
  /// Configured folders that hold songs win, several of them collapse to their
  /// common ancestor, and if none match the scanned paths the root is the common
  /// ancestor of the songs themselves. Only sub-folders with songs are listed,
  /// so a shallow root never exposes unrelated directories.
  static String? resolveLibraryRoot({
    required List<Song> allSongs,
    required List<String> configuredFolders,
  }) =>
      _remembered(
        ('root', configuredFolders.join('\u0000')),
        allSongs,
        const ['url'],
        (rows) => {
          'op': 'root',
          'songs': rows,
          'configuredFolders': configuredFolders,
        },
      )['root'] as String?;

  static List<Song> sortSongs(
    List<Song> songs,
    SongSortOrder sortOrder, {
    UserDataState? userData,
    ShuffleConfig? shuffleConfig,
    Map<String, int>? playCounts,
    Map<String, double>? lastPlayedTimestamps,
    Map<String, SongAffinity>? affinities,
    TasteSnapshot? tasteSnapshot,
  }) {
    return _applyOrder(
      songs,
      _sortedIndices(
        songs,
        sortOrder,
        userData: userData,
        shuffleConfig: shuffleConfig,
        playCounts: playCounts,
        lastPlayedTimestamps: lastPlayedTimestamps,
        affinities: affinities,
        tasteSnapshot: tasteSnapshot,
      ),
      sortOrder,
    );
  }

  static Future<List<Song>> sortSongsInBackground(
    List<Song> songs,
    SongSortOrder sortOrder, {
    UserDataState? userData,
    ShuffleConfig? shuffleConfig,
    Map<String, double>? lastPlayedTimestamps,
    Map<String, SongAffinity>? affinities,
    TasteSnapshot? tasteSnapshot,
  }) async {
    if (songs.length < 2) return songs;
    final indices = await Isolate.run(
      () => _sortedIndices(
        songs,
        sortOrder,
        userData: userData,
        shuffleConfig: shuffleConfig,
        lastPlayedTimestamps: lastPlayedTimestamps,
        affinities: affinities,
        tasteSnapshot: tasteSnapshot,
      ),
    );
    return _applyOrder(songs, indices, sortOrder);
  }

  static List<dynamic> _sortedIndices(
    List<Song> songs,
    SongSortOrder sortOrder, {
    UserDataState? userData,
    ShuffleConfig? shuffleConfig,
    Map<String, int>? playCounts,
    Map<String, double>? lastPlayedTimestamps,
    Map<String, SongAffinity>? affinities,
    TasteSnapshot? tasteSnapshot,
  }) =>
      _view({
        'op': 'sort',
        ..._sortRequest(
          songs,
          sortOrder,
          userData: userData,
          shuffleConfig: shuffleConfig,
          playCounts: playCounts,
          lastPlayedTimestamps: lastPlayedTimestamps,
          affinities: affinities,
          tasteSnapshot: tasteSnapshot,
        ),
      })['order'] as List;

  static LibraryFolderContent getFolderContent({
    required List<Song> allSongs,
    required String currentFullPath,
    SongSortOrder sortOrder = SongSortOrder.title,
    UserDataState? userData,
    ShuffleConfig? shuffleConfig,
    Map<String, int>? playCounts,
    Map<String, double>? lastPlayedTimestamps,
    Map<String, SongAffinity>? affinities,
    TasteSnapshot? tasteSnapshot,
  }) {
    // The tree depends on the paths alone; only the songs lying directly in
    // the folder are sorted.
    final reply = _remembered(
      ('folder', currentFullPath),
      allSongs,
      const ['url'],
      (rows) => {'op': 'folder', 'root': currentFullPath, 'songs': rows},
    );

    return LibraryFolderContent(
      subFolders: [
        for (final name in reply['subFolders'] as List) name as String
      ],
      immediateSongs: sortSongs(
        _applyOrder(allSongs, reply['immediate'] as List),
        sortOrder,
        userData: userData,
        shuffleConfig: shuffleConfig,
        playCounts: playCounts,
        lastPlayedTimestamps: lastPlayedTimestamps,
        affinities: affinities,
        tasteSnapshot: tasteSnapshot,
      ),
      allSongsInFolder: _applyOrder(allSongs, reply['all'] as List, sortOrder),
      subFolderSongs: {
        for (final entry
            in (reply['subFolderSongs'] as Map<String, dynamic>).entries)
          entry.key: _applyOrder(allSongs, entry.value as List, sortOrder),
      },
    );
  }

  /// Splits a multi-artist string into individual artist names, handling
  /// `&`, `/`, `;`, commas, `and`, `x`, `ft.`, `feat.` and `vs.`.
  static List<String> splitArtistNames(String artistField) => [
        for (final name
            in _view({'op': 'splitArtists', 'artist': artistField})['artists']
                as List)
          name as String,
      ];

  static bool looksLikeArtist(List<Song> songs, String title) => _view({
        'op': 'looksLikeArtist',
        'songs': _rowsOf(songs, const ['artist']),
        'title': title,
      })['value'] as bool;

  static Map<String, List<Song>> groupByArtist(List<Song> songs) => _groups(
        _remembered(
          'groupArtist',
          songs,
          const ['artist', 'title', 'album'],
          (rows) => {'op': 'groupArtist', 'songs': rows},
        ),
        songs,
      );

  static Map<String, List<Song>> groupByAlbum(List<Song> songs) => _groups(
        _remembered(
          'groupAlbum',
          songs,
          const ['album', 'title'],
          (rows) => {'op': 'groupAlbum', 'songs': rows},
        ),
        songs,
      );

  /// Returns sorted album names from [albumMap] with most tracks first.
  static List<String> sortAlbumsByTrackCount(
          Map<String, List<Song>> albumMap) =>
      _namesByCount(albumMap, 'namesByTracks');

  /// Returns sorted artist names from [artistMap] with most tracks first.
  static List<String> sortArtistsByTrackCount(
          Map<String, List<Song>> artistMap) =>
      _namesByCount(artistMap, 'namesByTracks');

  /// Groups [songs] by album, case-insensitively, preserving the first-seen
  /// casing as the display name.
  static Map<String, List<Song>> groupSongsByAlbum(List<Song> songs) => _groups(
        _view({
          'op': 'groupSongsByAlbum',
          'songs': _rowsOf(songs, const ['album']),
        }),
        songs,
      );

  /// Whether [songs] span more than one album.
  static bool hasMultipleAlbums(List<Song> songs) => _view({
        'op': 'multipleAlbums',
        'songs': _rowsOf(songs, const ['album']),
      })['value'] as bool;

  /// Returns album names ordered by total plays (descending), then track
  /// count, then name — so an artist's biggest albums lead the chip row.
  static List<String> sortAlbumsByTotalPlays(
    Map<String, List<Song>> albumGroups, {
    Map<String, int>? playCounts,
  }) {
    final request = _groupsRequest(albumGroups, 'namesByPlays');
    if (playCounts != null) request['playCounts'] = playCounts;
    return [for (final name in _view(request)['names'] as List) name as String];
  }

  /// The song whose cover represents a whole collection — an album, an artist,
  /// a playlist or a folder. Picks the most-listened track with a cover,
  /// preferring file-backed art over streamed URLs.
  static Song? pickCoverSong(
    List<Song> songs, {
    Map<String, int>? playCounts,
  }) {
    final index = _view({
      'op': 'coverSong',
      'songs': _rowsOf(songs, const ['title', 'play_count', 'cover_url']),
      if (playCounts != null) 'playCounts': playCounts,
    })['index'] as int?;
    return index == null ? null : songs[index];
  }

  static Map<String, Object?> _sortRequest(
    List<Song> songs,
    SongSortOrder sortOrder, {
    UserDataState? userData,
    ShuffleConfig? shuffleConfig,
    Map<String, int>? playCounts,
    Map<String, double>? lastPlayedTimestamps,
    Map<String, SongAffinity>? affinities,
    TasteSnapshot? tasteSnapshot,
  }) {
    final request = <String, Object?>{
      'songs': _rowsOf(songs, _sortFields(sortOrder)),
      'order': sortOrder.name,
    };
    if (playCounts != null) request['playCounts'] = playCounts;
    if (lastPlayedTimestamps != null) {
      request['lastPlayed'] = lastPlayedTimestamps;
    }
    if (affinities != null) {
      request['affinities'] = {
        for (final entry in affinities.entries)
          entry.key: {
            'affinity': entry.value.affinity,
            'playCount': entry.value.playCount,
            'skipRate': entry.value.skipRate,
            'recentSaturation': entry.value.recentSaturation,
          },
      };
    }
    if (sortOrder != SongSortOrder.recommended ||
        userData == null ||
        shuffleConfig == null) {
      return request;
    }

    request['weights'] = ShuffleWeights.fallback(shuffleConfig).toNative();
    if (tasteSnapshot == null) return request;

    request['taste'] = nativeTasteSnapshot(tasteSnapshot);
    request['familiarity'] = 1 - shuffleConfig.discoveryLevel;
    request['favoriteMultiplier'] = shuffleConfig.favoriteMultiplier;
    request['suggestLessMultiplier'] = shuffleConfig.suggestLessMultiplier;
    final artistKeys = tasteArtistKeys([
      for (final song in songs) (artist: song.artist, filename: song.filename),
    ]);
    request['artistKeys'] = {
      for (var index = 0; index < songs.length; index++)
        songs[index].filename: artistKeys[index],
    };
    final playlists = _userPlaylistFilenames(userData);
    request['favorites'] = [
      for (final song in songs)
        if (userData.isFavorite(song.filename)) song.filename
    ];
    request['suggestLess'] = [
      for (final song in songs)
        if (userData.isSuggestLess(song.filename)) song.filename
    ];
    request['playlist'] = playlists.toList();
    return request;
  }

  static Set<String> _userPlaylistFilenames(UserDataState userData) => {
        for (final playlist in userData.playlists)
          if (!playlist.isRecommendation)
            for (final song in playlist.songs) song.songFilename,
      };

  static Map<String, dynamic> _view(Map<String, Object?> request) =>
      NativeAccel.libraryView(request);

  static const int _rememberedLimit = 12;
  static final Map<Object, (List<Song>, Map<String, dynamic>)> _replies = {};

  /// A whole-library answer, kept while the [fields] it was worked out from
  /// stay the same. Every counted play publishes a new song list, and neither
  /// the folders nor the groups depend on play counts.
  static Map<String, dynamic> _remembered(
    Object key,
    List<Song> songs,
    List<String> fields,
    Map<String, Object?> Function(List<Map<String, Object?>> rows) request,
  ) {
    final kept = _replies.remove(key);
    final reply = kept != null && _sameRows(kept.$1, songs, fields)
        ? kept.$2
        : _view(request(_rowsOf(songs, fields)));
    _replies[key] = (songs, reply);
    if (_replies.length > _rememberedLimit) {
      _replies.remove(_replies.keys.first);
    }
    return reply;
  }

  static bool _sameRows(List<Song> a, List<Song> b, List<String> fields) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      final left = a[index];
      final right = b[index];
      if (identical(left, right)) continue;
      if (left.filename != right.filename) return false;
      for (final field in fields) {
        if (_field(left, field) != _field(right, field)) return false;
      }
    }
    return true;
  }

  /// Only the fields the requested rule reads: a sort of a large library
  /// should not pay to encode artwork URLs and durations it never looks at.
  static List<Map<String, Object?>> _rowsOf(
    List<Song> songs,
    List<String> fields,
  ) =>
      [
        for (final song in songs)
          {
            'filename': song.filename,
            for (final field in fields) field: _field(song, field),
          }
      ];

  static Object? _field(Song song, String field) => switch (field) {
        'title' => song.title,
        'artist' => song.artist,
        'album' => song.album,
        'genres' => song.genres,
        'url' => song.url,
        'play_count' => song.playCount,
        'mtime' => song.mtime,
        'created_epoch_sec' => song.createdEpochSec,
        'song_date_epoch_sec' => song.songDateEpochSec,
        'cover_url' => song.coverUrl,
        _ => throw ArgumentError('unknown row field: $field'),
      };

  static List<String> _sortFields(SongSortOrder order) => switch (order) {
        SongSortOrder.title => const ['title'],
        SongSortOrder.artist => const ['title', 'artist'],
        SongSortOrder.album => const ['title', 'album', 'song_date_epoch_sec'],
        SongSortOrder.dateAdded => const ['created_epoch_sec', 'mtime'],
        SongSortOrder.playCount => const ['play_count'],
        SongSortOrder.recommended => const [
            'title',
            'album',
            'play_count',
            'created_epoch_sec',
            'genres',
          ],
        SongSortOrder.songDateNewOld || SongSortOrder.songDateOldNew => const [
            'title',
            'song_date_epoch_sec'
          ],
        SongSortOrder.recentlyPlayed => const ['title'],
      };

  static List<Song> _applyOrder(
    List<Song> songs,
    List<dynamic> order, [
    SongSortOrder? sortOrder,
  ]) {
    final ordered = [
      for (final index in order) songs[(index as num).toInt()],
    ];
    return switch (sortOrder) {
      SongSortOrder.songDateNewOld ||
      SongSortOrder.songDateOldNew =>
        _settleEqualDates(ordered),
      _ => ordered,
    };
  }

  /// Song dates are often only a year, so whole albums share one. Songs of the
  /// same date go album by album, in track order.
  static List<Song> _settleEqualDates(List<Song> songs) {
    final settled = <Song>[];
    var start = 0;
    while (start < songs.length) {
      final date = songs[start].songDateEpochSec;
      var end = start + 1;
      while (end < songs.length && songs[end].songDateEpochSec == date) {
        end++;
      }
      if (end - start == 1) {
        settled.add(songs[start]);
      } else {
        settled.addAll(_byAlbumAndTrack(songs.sublist(start, end)));
      }
      start = end;
    }
    return settled;
  }

  static List<Song> _byAlbumAndTrack(List<Song> songs) {
    TrackPositions.instance.request(songs);
    final rows = [
      for (final (index, song) in songs.indexed)
        (
          song: song,
          index: index,
          album: song.album.trim().toLowerCase(),
          at: TrackPositions.instance.of(song),
        ),
    ];
    rows.sort((a, b) {
      if (a.album != b.album) {
        if (a.album.isEmpty) return 1;
        if (b.album.isEmpty) return -1;
        return a.album.compareTo(b.album);
      }
      final disc = a.at.disc.compareTo(b.at.disc);
      if (disc != 0) return disc;
      final track = a.at.track.compareTo(b.at.track);
      return track != 0 ? track : a.index.compareTo(b.index);
    });
    return [for (final row in rows) row.song];
  }

  static Map<String, List<Song>> _groups(
    Map<String, dynamic> reply,
    List<Song> songs,
  ) =>
      {
        for (final group in reply['groups'] as List)
          (group as Map<String, dynamic>)['name'] as String: _applyOrder(
            songs,
            group['indices'] as List,
          ),
      };

  static Map<String, Object?> _groupsRequest(
    Map<String, List<Song>> groups,
    String op,
  ) {
    final songs = <Song>[];
    final definitions = <Map<String, Object?>>[];
    for (final entry in groups.entries) {
      final indices = <int>[];
      for (final song in entry.value) {
        indices.add(songs.length);
        songs.add(song);
      }
      definitions.add({'name': entry.key, 'indices': indices});
    }
    return {
      'op': op,
      'songs': _rowsOf(songs, const ['play_count']),
      'groups': definitions,
    };
  }

  static List<String> _namesByCount(
    Map<String, List<Song>> groups,
    String op,
  ) {
    // Only the size of each group is read, so no song rows are sent.
    final request = {
      'op': op,
      'groups': [
        for (final entry in groups.entries)
          {
            'name': entry.key,
            'indices': [for (var i = 0; i < entry.value.length; i++) i],
          },
      ],
    };
    return [for (final name in _view(request)['names'] as List) name as String];
  }
}

/// Memoizes the native library views a collection screen needs per build.
class CollectionViewCache {
  Object? _albumKey;
  ({
    bool multiAlbum,
    Map<String, List<Song>> groups,
    List<String> ordered
  })? _album;
  Object? _sortKey;
  List<Song>? _sorted;

  ({bool multiAlbum, Map<String, List<Song>> groups, List<String> ordered})
      _albumFor(List<Song> songs, Map<String, int>? playCounts) {
    final key = (songs, playCounts);
    final cached = _album;
    if (cached != null && _albumKey == key) return cached;
    final multiAlbum = LibraryLogic.hasMultipleAlbums(songs);
    final groups = multiAlbum
        ? LibraryLogic.groupSongsByAlbum(songs)
        : const <String, List<Song>>{};
    final ordered = multiAlbum
        ? LibraryLogic.sortAlbumsByTotalPlays(groups, playCounts: playCounts)
        : const <String>[];
    final value = (multiAlbum: multiAlbum, groups: groups, ordered: ordered);
    _albumKey = key;
    _album = value;
    return value;
  }

  bool hasMultipleAlbums(List<Song> songs, {Map<String, int>? playCounts}) =>
      _albumFor(songs, playCounts).multiAlbum;

  Map<String, List<Song>> albumGroups(
    List<Song> songs, {
    Map<String, int>? playCounts,
  }) =>
      _albumFor(songs, playCounts).groups;

  List<String> orderedAlbums(
    List<Song> songs, {
    Map<String, int>? playCounts,
  }) =>
      _albumFor(songs, playCounts).ordered;

  List<Song> sortSongs(
    List<Song> songs,
    SongSortOrder order, {
    UserDataState? userData,
    ShuffleConfig? shuffleConfig,
    Map<String, int>? playCounts,
    Map<String, double>? lastPlayedTimestamps,
  }) {
    final key = (
      songs,
      order,
      userData?.favorites,
      userData?.suggestLess,
      userData?.playlists,
      shuffleConfig,
      playCounts,
      lastPlayedTimestamps,
      TrackPositions.instance.revision.value,
    );
    final cached = _sorted;
    if (cached != null && _sortKey == key) return cached;
    final sorted = LibraryLogic.sortSongs(
      songs,
      order,
      userData: userData,
      shuffleConfig: shuffleConfig,
      playCounts: playCounts,
      lastPlayedTimestamps: lastPlayedTimestamps,
    );
    _sortKey = key;
    _sorted = sorted;
    return sorted;
  }
}
