import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/models/beat_map.dart';
import '../domain/services/cache_policy.dart';
import '../models/song.dart';
import 'media_decode_gate.dart';
import 'online_audio_cache.dart';
import 'track_analysis_service.dart';
import 'wispie_cache.dart';

/// Produces and caches the [BeatMap] for a song.
///
/// The decode and the analysis run in the native core through
/// [TrackAnalysisService], which shares one decode with the waveform and
/// reports beat maps of the decoded prefix while it runs, so the visualiser
/// locks on within seconds of a track starting instead of after the whole file.
class BeatAnalysisService {
  // The cache argument is kept so callers construct this the same way as the
  // other media services; the analysis owns the cache layout.
  BeatAnalysisService(WispieCache _) {
    _subscriptions.add(_analysis.partialBeatMaps.listen((partial) {
      _publishPartial(partial.filename, partial.map);
    }));
    _subscriptions.add(_analysis.beatMapsWritten.listen((filename) {
      _latestPartialMaps.remove(filename);
      if (!_analyzed.isClosed) _analyzed.add(filename);
    }));
  }

  final TrackAnalysisService _analysis = TrackAnalysisService.instance;
  final List<StreamSubscription<Object?>> _subscriptions = [];

  final StreamController<String> _analyzed =
      StreamController<String>.broadcast();

  /// Filenames whose map just landed in the cache. A streamed track is only
  /// complete once its download finished, which can be well after the screen
  /// asked for a map, so consumers re-read when their track shows up here.
  Stream<String> get analyzedFilenames => _analyzed.stream;

  final StreamController<({String filename, BeatMap map})> _partialMaps =
      StreamController.broadcast();
  final Map<String, BeatMap> _latestPartialMaps = {};

  /// Maps of a decoded prefix, each covering more of the track than the last.
  Stream<({String filename, BeatMap map})> get partialMaps =>
      _partialMaps.stream;
  BeatMap? partialMap(String filename) => _latestPartialMaps[filename];

  void _publishPartial(String filename, BeatMap map) {
    if (map.durationMs <= (_latestPartialMaps[filename]?.durationMs ?? 0)) {
      return;
    }
    _latestPartialMaps[filename] = map;
    if (!_partialMaps.isClosed) {
      _partialMaps.add((filename: filename, map: map));
    }
  }

  /// Bounds how much speculative work can pile up if the user skips tracks
  /// rapidly. Prefetches beyond this are dropped rather than queued.
  static const int _maxQueuedPrefetch = 2;
  int _queuedPrefetch = 0;
  final Set<String> _prefetching = {};

  /// The cached map for [filename], or null if it has not been analysed yet.
  /// Never triggers analysis — for callers that want an instant answer.
  Future<BeatMap?> readCached(String filename) =>
      _analysis.readBeatMap(filename);

  /// The [BeatMap] for [song], analysing it if needed.
  ///
  /// A streamed track has no local file and `song.url` is an http URL, so the
  /// map is built from its download. Partial maps follow the download as it
  /// arrives through [partialMaps]; this completes with the whole track's map
  /// once the download finished.
  Future<BeatMap?> analyzeSong(Song song) async {
    if (!song.isRemote) {
      return analyze(song.filename, song.url, total: song.duration);
    }

    final cached = await readCached(song.filename);
    if (cached != null) return cached;
    final id = song.isYoutube ? song.remoteId : null;
    if (id == null || id.isEmpty) return null;

    final map = await _completeMap(
      _analysis.analyzeStreamed(
        song.filename,
        id,
        total: song.duration ?? Duration.zero,
      ),
    );
    return map ?? await readCached(song.filename);
  }

  /// Speculatively analyses [song] if its audio is already on disk.
  ///
  /// Unlike [analyzeSong] this never waits for a download: it is called on
  /// every track change, including the speculative look-ahead, and a pending
  /// wait per skipped track would pile up.
  void prefetchSong(Song song) {
    if (!song.isRemote) {
      prefetch(song.filename, song.url, total: song.duration);
      return;
    }
    final id = song.isYoutube ? song.remoteId : null;
    if (id == null || id.isEmpty) return;
    unawaited(() async {
      final file = await OnlineAudioCache.instance
          .completeFile(OnlineAudioCache.providerYouTube, id);
      if (file == null) return;
      prefetch(song.filename, file.path, total: song.duration);
    }());
  }

  /// The [BeatMap] for [filename], analysing and caching it if needed.
  ///
  /// Returns null when the file cannot be decoded. Concurrent calls for the same
  /// song share one analysis.
  Future<BeatMap?> analyze(
    String filename,
    String path, {
    Duration? total,
    MediaDecodePriority priority = MediaDecodePriority.high,
  }) async {
    if (path.isEmpty || path.startsWith('http')) return null;
    final cached = await readCached(filename);
    if (cached != null) return cached;
    final map = await _completeMap(_analysis.analyzeFile(
      filename,
      path,
      total: total ?? Duration.zero,
      priority: priority,
    ));
    return map ?? await readCached(filename);
  }

  /// Speculatively analyses [filename] so it is ready when the track starts.
  /// Cheap to call repeatedly: already-cached songs return immediately.
  void prefetch(String filename, String path, {Duration? total}) {
    if (path.isEmpty || path.startsWith('http')) return;
    if (_queuedPrefetch >= _maxQueuedPrefetch) return;
    if (!_prefetching.add(filename)) return;

    _queuedPrefetch++;
    unawaited(() async {
      try {
        await analyze(
          filename,
          path,
          total: total,
          priority: MediaDecodePriority.normal,
        );
      } catch (e) {
        debugPrint('BeatAnalysisService: prefetch failed for $filename: $e');
      } finally {
        _queuedPrefetch--;
        _prefetching.remove(filename);
      }
    }());
  }

  /// The complete map [updates] ends with, or null when it never produced one.
  Future<BeatMap?> _completeMap(Stream<TrackAnalysisUpdate> updates) async {
    BeatMap? complete;
    try {
      await for (final update in updates) {
        if (update.beatsComplete && update.beats != null) {
          complete = update.beats;
        }
      }
    } on Object catch (error) {
      debugPrint('BeatAnalysisService: analysis failed: $error');
    }
    return complete;
  }

  /// Clears every cached beat map. Used by storage management.
  Future<void> clearCache() async {
    await BeatAnalysisService.clearCachedMaps();
  }

  static Future<void> clearCachedMaps() =>
      WispieCache.instance.clearBucket(CacheBucket.beatMaps);

  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }
}
