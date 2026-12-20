// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../domain/models/beat_map.dart';
import '../domain/services/cache_policy.dart';
import '../domain/services/native_accel.dart';
import 'media_decode_gate.dart';
import 'online_audio_cache.dart';
import 'wispie_cache.dart';

/// One step of a track's analysis. Either half may be absent: a step carries
/// whatever the decoder just learned.
class TrackAnalysisUpdate {
  /// Waveform bars so far. Fewer than [waveformBarCount] while the track is
  /// still decoding or downloading; each bar already sits at its final place.
  final List<double>? bars;
  final bool barsComplete;

  /// Beat map of the decoded prefix, or of the whole track once complete.
  final BeatMap? beats;
  final bool beatsComplete;

  const TrackAnalysisUpdate({
    this.bars,
    this.barsComplete = false,
    this.beats,
    this.beatsComplete = false,
  });
}

/// Decodes each track once for both the seek-bar waveform and the beat map,
/// and reports both while the decode runs.
///
/// The waveform and the visualiser used to decode separately and in series, so
/// the bars waited for the whole waveform decode and then for a full PCM
/// decode of their own. Here both come out of the same pass, the first results
/// land within the first seconds of audio, and a streamed track is analysed
/// from its download while it is still arriving.
class TrackAnalysisService {
  TrackAnalysisService._(this._cache);

  static final TrackAnalysisService instance =
      TrackAnalysisService._(WispieCache.instance);

  final WispieCache _cache;
  final Map<String, _AnalysisRun> _runs = {};

  final StreamController<({String filename, BeatMap map})> _partialBeats =
      StreamController.broadcast();
  final StreamController<String> _beatsWritten =
      StreamController<String>.broadcast();

  /// Beat maps of a decoded prefix, for whoever draws the current track.
  Stream<({String filename, BeatMap map})> get partialBeatMaps =>
      _partialBeats.stream;

  /// Filenames whose complete beat map was just written to the cache.
  Stream<String> get beatMapsWritten => _beatsWritten.stream;

  /// Download growth before a streamed track is analysed again: the first pass
  /// needs only a few seconds of audio, later ones wait for a real gain.
  static const int _firstStreamBytes = 160 * 1024;
  static const int _minStreamStep = 192 * 1024;

  /// A download that has not finished in this long is not followed further;
  /// the next play asks again.
  static const Duration _downloadWait = Duration(minutes: 20);
  static const Duration _idlePoll = Duration(seconds: 30);

  /// The cached beat map for [filename], or null. An unreadable entry is
  /// deleted so the next analysis replaces it.
  Future<BeatMap?> readBeatMap(String filename) async {
    if (filename.isEmpty) return null;
    final file = await _cache.beatMapFile(filename);
    try {
      if (!await file.exists()) return null;
      final json = jsonDecode(await file.readAsString());
      final map = json is Map<String, dynamic> ? BeatMap.fromJson(json) : null;
      if (map == null) await _deleteQuietly(file);
      return map;
    } on Object catch (error) {
      debugPrint('TrackAnalysis: beat cache read failed for $filename: $error');
      await _deleteQuietly(file);
      return null;
    }
  }

  /// Analyses the local file at [path]. Concurrent callers share one decode,
  /// and a late caller first receives what is already known.
  Stream<TrackAnalysisUpdate> analyzeFile(
    String filename,
    String path, {
    Duration total = Duration.zero,
    MediaDecodePriority priority = MediaDecodePriority.high,
  }) {
    if (filename.isEmpty || path.isEmpty || path.startsWith('http')) {
      return const Stream.empty();
    }
    return _share('file|$filename|$path', (run) async {
      await _analyzeOnce(filename, path, total, run, priority: priority);
    });
  }

  /// Analyses the streamed track [videoId] from its download: the growing
  /// partial file while it arrives, then the finished file, which is cached.
  Stream<TrackAnalysisUpdate> analyzeStreamed(
    String filename,
    String videoId, {
    Duration total = Duration.zero,
  }) {
    if (filename.isEmpty || videoId.isEmpty) return const Stream.empty();
    return _share('stream|$filename', (run) async {
      await _followDownload(filename, videoId, total, run);
    });
  }

  Stream<TrackAnalysisUpdate> _share(
    String key,
    Future<void> Function(_AnalysisRun run) body,
  ) {
    final existing = _runs[key];
    if (existing != null) return existing.attach();

    final run = _AnalysisRun();
    _runs[key] = run;
    unawaited(() async {
      try {
        await body(run);
      } on Object catch (error, stack) {
        debugPrint('TrackAnalysis: $key failed: $error');
        run.addError(error, stack);
      } finally {
        // Unregister before closing, so a request landing right after the cache
        // write reads the cache instead of this finished run.
        _runs.remove(key);
        await run.close();
      }
    }());
    return run.attach();
  }

  Future<void> _followDownload(
    String filename,
    String videoId,
    Duration total,
    _AnalysisRun run,
  ) async {
    final cache = OnlineAudioCache.instance;
    final deadline = DateTime.now().add(_downloadWait);
    var analyzedBytes = 0;
    var partialFailed = false;

    while (true) {
      // Subscribed before the checks, so an event between them is not missed.
      final changed = Completer<void>();
      void wake(String id) {
        if (id == videoId && !changed.isCompleted) changed.complete();
      }

      final subscriptions = [
        cache.completions.listen(wake),
        cache.progressUpdates.listen(wake),
      ];
      try {
        final complete =
            await cache.completeFile(OnlineAudioCache.providerYouTube, videoId);
        if (complete != null) {
          await _analyzeOnce(filename, complete.path, total, run);
          return;
        }
        if (DateTime.now().isAfter(deadline)) return;

        final progress = cache.progressFor(videoId);
        // Partial passes only serve someone watching: nobody draws a track
        // that was skipped, and its finished download is analysed anyway.
        if (progress != null && run.hasListener && !partialFailed) {
          final step = math.max(_minStreamStep, progress.total ~/ 8);
          final due = analyzedBytes == 0
              ? progress.written >= _firstStreamBytes
              : progress.written >= analyzedBytes + step;
          if (due && progress.written < progress.total) {
            analyzedBytes = progress.written;
            try {
              await _analyzeOnce(filename, progress.path, total, run,
                  partial: true);
            } on Object catch (error) {
              // Some containers cannot be read until their index arrives at
              // the end; the finished file still is.
              debugPrint('TrackAnalysis: partial read of $videoId: $error');
              if (analyzedBytes >= progress.total ~/ 2) partialFailed = true;
            }
            continue;
          }
        }

        await changed.future.timeout(_idlePoll, onTimeout: () {});
      } finally {
        for (final subscription in subscriptions) {
          await subscription.cancel();
        }
      }
    }
  }

  /// One decode of [path]. A [partial] file is still downloading, so nothing
  /// it produces is cached.
  Future<void> _analyzeOnce(
    String filename,
    String path,
    Duration total,
    _AnalysisRun run, {
    bool partial = false,
    MediaDecodePriority priority = MediaDecodePriority.high,
  }) async {
    final wantBars = !await _waveformCached(filename);
    final wantBeats = await readBeatMap(filename) == null;
    if (!wantBars && !wantBeats) return;

    final writes = <Future<void>>[];
    final done = Completer<void>();
    final port = ReceivePort();
    final subscription = port.listen((message) {
      if (message == null) {
        if (!done.isCompleted) done.complete();
        return;
      }
      if (message is! Map) return;
      final complete = message['complete'] == true && !partial;
      switch (message['kind']) {
        case 'waveform':
          final bars = [
            for (final value in (message['bars'] as List? ?? const []))
              (value as num).toDouble(),
          ];
          if (bars.isEmpty) return;
          run.add(TrackAnalysisUpdate(bars: bars, barsComplete: complete));
          if (complete) writes.add(_writeWaveform(filename, bars));
        case 'beats':
          final raw = message['map'];
          if (raw is! Map) return;
          final map = NativeAccel.beatMapFromJson(raw.cast<String, dynamic>());
          if (!complete && map.hasBands) {
            _partialBeats.add((filename: filename, map: map));
          }
          run.add(TrackAnalysisUpdate(beats: map, beatsComplete: complete));
          if (complete) writes.add(_writeBeatMap(filename, map));
      }
    });

    try {
      await MediaDecodeGate.run(
        () => NativeAccel.analyzeMediaInBackground(
          path,
          events: port.sendPort,
          waveformBars: wantBars ? waveformBarCount : null,
          beats: wantBeats,
          duration: total,
          partial: partial,
        ),
        priority: priority,
      );
    } finally {
      // The sentinel follows the last event on the same port, so every result
      // is handled before the caches are trusted.
      await done.future.timeout(const Duration(seconds: 5), onTimeout: () {});
      await subscription.cancel();
      port.close();
      await Future.wait(writes);
    }
  }

  Future<bool> _waveformCached(String filename) async {
    final file = await _cache.waveformFile(filename);
    return readWaveformCacheFile(file.path) != null;
  }

  Future<void> _writeWaveform(String filename, List<double> bars) async {
    if (bars.length < waveformBarCount) return;
    try {
      final path = (await _cache.waveformFile(filename)).path;
      final ok = await Isolate.run(() => writeWaveformCacheFile(path, bars));
      if (!ok) debugPrint('TrackAnalysis: could not cache waveform $filename');
    } on Object catch (error) {
      debugPrint('TrackAnalysis: waveform write failed for $filename: $error');
    }
  }

  Future<void> _writeBeatMap(String filename, BeatMap map) async {
    try {
      final file = await _cache.beatMapFile(filename);
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(map.toJson()), flush: true);
      await temp.rename(file.path);
      _beatsWritten.add(filename);
    } on Object catch (error) {
      debugPrint(
          'TrackAnalysis: beat cache write failed for $filename: $error');
    }
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // The next successful write replaces it.
    }
  }
}

/// One shared analysis. A late subscriber is handed the latest bars and beat
/// map first, instead of nothing.
class _AnalysisRun {
  final StreamController<TrackAnalysisUpdate> _controller =
      StreamController<TrackAnalysisUpdate>.broadcast();
  TrackAnalysisUpdate? _bars;
  TrackAnalysisUpdate? _beats;

  bool get hasListener => _controller.hasListener;

  void add(TrackAnalysisUpdate update) {
    if (update.bars != null) _bars = update;
    if (update.beats != null) _beats = update;
    if (!_controller.isClosed) _controller.add(update);
  }

  void addError(Object error, StackTrace stack) {
    if (!_controller.isClosed) _controller.addError(error, stack);
  }

  Stream<TrackAnalysisUpdate> attach() {
    final snapshot = [
      if (_bars != null) _bars!,
      if (_beats != null) _beats!,
    ];
    if (snapshot.isEmpty) return _controller.stream;
    return Stream<TrackAnalysisUpdate>.multi((sink) {
      snapshot.forEach(sink.add);
      final subscription = _controller.stream.listen(
        sink.add,
        onError: sink.addError,
        onDone: sink.close,
      );
      sink.onCancel = subscription.cancel;
    });
  }

  Future<void> close() async {
    if (!_controller.isClosed) await _controller.close();
  }
}
