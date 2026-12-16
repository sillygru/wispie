/// Two-stage smart shuffle weights.
///
/// Familiar scores tracks within artist buckets. Discover ranks tracks across
/// the pool using listening frequency, skip history and library newness.
///
/// Rust-backed, with no clock reads: callers pass the current [daypart]
/// (local hour ~/ 6) when time of day should count. Consumes [TasteSnapshot] from `taste_model.dart`.
library;

import 'dart:math';

import '../../data/rust/native_command.dart';
import 'native_accel.dart';
import 'shuffle_selector.dart' show ShuffleContext, selectSeedWeighted;
import 'taste_model.dart';

const double _minWeight = 1e-12;

/// A song, or a merge group of songs, that smart shuffle may choose.
///
/// The first of [filenames] is the version being scored; the rest only let
/// queue anti-repeat treat the group as one track. Merging never shares
/// favourites, play counts or playlist membership between versions.
class SmartCandidate<T> {
  final T item;
  final List<String> filenames;
  final String artistKey;
  final String albumKey;
  final List<String> genres;
  final int playCount;
  final bool isFavorite;
  final bool isSuggestLess;
  final bool isInPlaylist;

  const SmartCandidate({
    required this.item,
    required this.filenames,
    required this.artistKey,
    required this.albumKey,
    this.genres = const [],
    this.playCount = 0,
    this.isFavorite = false,
    this.isSuggestLess = false,
    this.isInPlaylist = false,
  });
}

/// Probability of every candidate in [pool]. Keys are the candidates' items.
///
/// [context] only changes one thing: anti-repeat is skipped for `sort`. Bucket
/// shares are the same for every context, so scoped pools stay correct without
/// special casing.
Map<T, double> computeSmartWeights<T>({
  required List<SmartCandidate<T>> pool,
  required TasteSnapshot taste,
  required double familiarity,
  required ShuffleContext context,
  String? currentArtist,
  String? currentFilename,
  Map<String, int> historyIndex = const {},
  int historyLimit = 0,
  double favoriteMultiplier = 1.0,
  double suggestLessMultiplier = 1.0,
  int? daypart,
}) {
  final reply = runCoreCommand(
    'smart_weights',
    _smartRequest(
      pool: pool,
      taste: taste,
      familiarity: familiarity,
      context: context,
      currentArtist: currentArtist,
      currentFilename: currentFilename,
      historyIndex: historyIndex,
      historyLimit: historyLimit,
      favoriteMultiplier: favoriteMultiplier,
      suggestLessMultiplier: suggestLessMultiplier,
      daypart: daypart,
    ),
  );
  final weights = (reply['weights'] as List).cast<num>();
  return {
    for (var i = 0; i < pool.length; i++) pool[i].item: weights[i].toDouble()
  };
}

Map<String, Object?> _smartRequest<T>({
  required List<SmartCandidate<T>> pool,
  required TasteSnapshot taste,
  required double familiarity,
  required ShuffleContext context,
  required String? currentArtist,
  required String? currentFilename,
  required Map<String, int> historyIndex,
  required int historyLimit,
  required double favoriteMultiplier,
  required double suggestLessMultiplier,
  required int? daypart,
}) =>
    {
      'pool': _poolNative(pool),
      'taste': _tasteNative(taste),
      'familiarity': familiarity,
      'context': context.name,
      'currentArtistKey': currentArtist == null
          ? ''
          : tasteArtistKey(currentArtist, currentFilename ?? ''),
      'historyIndex': historyIndex,
      'historyLimit': historyLimit,
      'favoriteMultiplier': favoriteMultiplier,
      'suggestLessMultiplier': suggestLessMultiplier,
      if (daypart != null) 'daypart': daypart,
    };

List<Map<String, Object?>> _poolNative<T>(List<SmartCandidate<T>> pool) => [
      for (final candidate in pool)
        {
          'filenames': candidate.filenames,
          'artistKey': candidate.artistKey,
          'albumKey': candidate.albumKey,
          if (candidate.genres.isNotEmpty) 'genres': candidate.genres,
          'playCount': candidate.playCount,
          'isFavorite': candidate.isFavorite,
          'isSuggestLess': candidate.isSuggestLess,
          'isInPlaylist': candidate.isInPlaylist,
        },
    ];

/// The snapshot in the native wire shape, for callers that hand it straight to
/// another native command.
Map<String, Object?> nativeTasteSnapshot(TasteSnapshot taste) =>
    _tasteNative(taste);

Map<String, Object?> _tasteNative(TasteSnapshot taste) => {
      'songs': {
        for (final entry in taste.songs.entries)
          entry.key: {
            'trendMass': entry.value.trendMass,
            'longMass': entry.value.longMass,
            'saturation': entry.value.saturation,
            'skipRate': entry.value.skipRate,
            'playCount': entry.value.playCount,
            'momentum': entry.value.momentum,
            'intentMass': entry.value.intentMass,
            if (entry.value.daypart case final daypart?) 'daypart': daypart,
          },
      },
      'artists': {
        for (final entry in taste.artists.entries)
          entry.key: {
            'trendMass': entry.value.trendMass,
            'longMass': entry.value.longMass,
            'momentum': entry.value.momentum,
            if (entry.value.daypart case final daypart?) 'daypart': daypart,
          },
      },
      'artistCoPlay': taste.artistCoPlay,
      'genreMass': taste.genreMass,
      'newness': taste.newness,
    };

/// Top [count] candidates by weight, with no artist holding more than
/// `max(2, ceil(N * P(artist)) + 1)` of them. Overflow fills the remaining
/// slots in rank order, so the list is always full when the pool allows it.
List<T> diversifiedTop<T>(
  List<SmartCandidate<T>> pool,
  Map<T, double> weights, {
  required int count,
}) {
  final indices = NativeAccel.diversifiedTop(
    pool: _poolNative(pool),
    weights: [for (final candidate in pool) weights[candidate.item] ?? 0.0],
    count: count,
  );
  return [for (final index in indices) pool[index].item];
}

/// Smart play order over [pool]: two-stage weights, adaptive spacing, then the
/// weighted race. Returns the pool items in play order.
List<T> orderSmartQueue<T>({
  required List<SmartCandidate<T>> pool,
  required TasteSnapshot taste,
  required double familiarity,
  required ShuffleContext context,
  required bool streakBreakerEnabled,
  String? currentArtist,
  String? currentFilename,
  Map<String, int> historyIndex = const {},
  int historyLimit = 0,
  double favoriteMultiplier = 1.0,
  double suggestLessMultiplier = 1.0,
  String? lastArtist,
  String? lastAlbum,
  int? daypart,
  Random? random,
}) {
  if (pool.length <= 1) return [for (final c in pool) c.item];
  final rng = random ?? Random();
  final reply = runCoreCommand('smart_queue_order', {
    ..._smartRequest(
      pool: pool,
      taste: taste,
      familiarity: familiarity,
      context: context,
      currentArtist: currentArtist,
      currentFilename: currentFilename,
      historyIndex: historyIndex,
      historyLimit: historyLimit,
      favoriteMultiplier: favoriteMultiplier,
      suggestLessMultiplier: suggestLessMultiplier,
      daypart: daypart,
    ),
    'streakBreakerEnabled': streakBreakerEnabled,
    'draws': [for (final _ in pool) rng.nextDouble()],
    'lastArtist': lastArtist,
    'lastAlbum': lastAlbum,
  });
  return [for (final i in (reply['order'] as List).cast<int>()) pool[i].item];
}

/// Draws the opening song of a smart shuffle from the same two-stage weights.
T? selectSmartSeed<T>({
  required List<SmartCandidate<T>> pool,
  required TasteSnapshot taste,
  required double familiarity,
  required ShuffleContext context,
  String? currentArtist,
  String? currentFilename,
  Map<String, int> historyIndex = const {},
  int historyLimit = 0,
  double favoriteMultiplier = 1.0,
  double suggestLessMultiplier = 1.0,
  int? daypart,
  Random? random,
}) {
  if (pool.isEmpty) return null;
  final weights = computeSmartWeights<T>(
    pool: pool,
    taste: taste,
    familiarity: familiarity,
    context: context,
    currentArtist: currentArtist,
    currentFilename: currentFilename,
    historyIndex: historyIndex,
    historyLimit: historyLimit,
    favoriteMultiplier: favoriteMultiplier,
    suggestLessMultiplier: suggestLessMultiplier,
    daypart: daypart,
  );
  return selectSeedWeighted<T>(
    [for (final c in pool) c.item],
    [for (final c in pool) weights[c.item] ?? _minWeight],
    random: random,
  );
}
