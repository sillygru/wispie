// SPDX-License-Identifier: GPL-3.0-only
import 'dart:io';
import 'dart:typed_data';

import '../../data/rust/native_command.dart';
import '../../data/rust/wispie_core.dart';

final cacheLayoutPolicy = runCoreCommand('cache_layout', {'op': 'policy'});

final _buckets = <String, Map>{
  for (final row in (cacheLayoutPolicy['buckets'] as List).cast<Map>())
    row['name'] as String: row,
};

/// How a bucket reacts to age and size pressure.
enum CacheRetention {
  /// Tiny and expensive to rebuild; only an explicit clear removes it.
  permanent,

  /// Rebuildable; trimmed least-recently-used when over budget.
  evictable,

  /// Only meaningful within one run; wiped on launch.
  scratch,
}

/// The distinct stores the app writes under its cache root.
///
/// Budgets are per bucket, so one runaway kind of file (covers, streamed audio)
/// can never push everything else out.
enum CacheBucket {
  covers,
  remoteArt,
  blurred,
  notification,
  waveforms,
  beatMaps,
  lyrics,
  palettes,
  youtube,
  iosProxies,
  scratch,
  onlineAudio;

  String get dirName => _buckets[name]!['directory'] as String;
  CacheRetention get retention =>
      CacheRetention.values.byName(_buckets[name]!['retention'] as String);
  int get budgetBytes => _buckets[name]!['budget_bytes'] as int;

  bool get isScratch => retention == CacheRetention.scratch;
  bool get isEvictable => retention == CacheRetention.evictable;
}

String _filename(String kind, String value) => runCoreCommand('cache_layout', {
      'op': 'filename',
      'kind': kind,
      'value': value,
    })['name'] as String;

String cacheKeyFor(String value) => _filename('hash', value);
String waveformCacheName(String filename) => _filename('waveform', filename);
String beatMapCacheName(String filename) => _filename('beat_map', filename);
String blurredCacheName(String filename) => _filename('blurred', filename);
String notificationCoverKey(String coverPath) =>
    _filename('notification_key', coverPath);
String notificationCoverName(String coverPath) =>
    _filename('notification', coverPath);
String remoteLyricsCacheName(String filename) =>
    _filename('remote_lyrics', filename);
String richLyricsCacheName(String filename) =>
    _filename('rich_lyrics', filename);
String songLyricsCacheName(String url) => _filename('song_lyrics', url);
String lyricsChoiceCacheName(String filename) =>
    _filename('lyrics_choice', filename);
String ffmpegCoverCacheName(String filename) =>
    _filename('ffmpeg_cover', filename);
String remoteArtCacheName(String url) => _filename('remote_art', url);

final String paletteIndexName = cacheLayoutPolicy['palette_index'] as String;
final int waveformBarCount = cacheLayoutPolicy['waveform_bars'] as int;

/// Empty when the bytes are not a current-format waveform, so callers fall back
/// to decoding the audio instead of drawing garbage.
List<double> decodeWaveformBars(Uint8List bytes) {
  if (bytes.length < 6) return const [];
  final reply = WispieCore.helper({
    'action': 'waveform_bars',
  }, bytes: bytes);
  return [
    for (final value in (reply['bars'] as List).cast<num>()) value.toDouble(),
  ];
}

/// Writes complete waveform samples using the shared binary cache format.
bool writeWaveformCacheFile(String path, List<double> samples) {
  try {
    return runCoreCommand('cache_layout', {
      'op': 'write_waveform',
      'path': path,
      'samples': [
        for (final sample in samples)
          sample.isFinite ? sample : (sample > 0 ? 1.0 : 0.0),
      ],
    })['written'] as bool;
  } on StateError {
    return false;
  }
}

/// Bars from the cache file at [path], or null when it is missing, retired or
/// truncated, which makes the caller decode again and repair the entry.
List<double>? readWaveformCacheFile(String path) {
  try {
    final file = File(path);
    if (!file.existsSync()) return null;
    final bars = decodeWaveformBars(file.readAsBytesSync());
    return bars.length >= waveformBarCount ? bars : null;
  } on Object {
    return null;
  }
}

/// File and byte counts for one [CacheBucket].
class CacheBucketUsage {
  const CacheBucketUsage({required this.files, required this.bytes});

  final int files;
  final int bytes;

  static const empty = CacheBucketUsage(files: 0, bytes: 0);
}

/// One consistent snapshot of everything on disk.
class CacheUsage {
  const CacheUsage(this.buckets);

  final Map<CacheBucket, CacheBucketUsage> buckets;

  static const empty = CacheUsage(<CacheBucket, CacheBucketUsage>{});

  int bytesOf(CacheBucket bucket) => buckets[bucket]?.bytes ?? 0;
  int filesOf(CacheBucket bucket) => buckets[bucket]?.files ?? 0;

  int get totalBytes =>
      buckets.values.fold(0, (sum, usage) => sum + usage.bytes);

  int get totalFiles =>
      buckets.values.fold(0, (sum, usage) => sum + usage.files);
}

/// Outcome of a maintenance sweep.
class CacheMaintenanceReport {
  const CacheMaintenanceReport({
    this.orphansDeleted = 0,
    this.evictedFiles = 0,
    this.reclaimedBytes = 0,
    this.legacyCleaned = false,
  });

  final int orphansDeleted;
  final int evictedFiles;
  final int reclaimedBytes;
  final bool legacyCleaned;

  int get deletedFiles => orphansDeleted + evictedFiles;
  bool get freedAnything => reclaimedBytes > 0;
}
