import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import '../../data/rust/native_command.dart';
import '../../data/rust/native_database.dart';

import '../../data/repositories/song_identity_repository.dart';
import 'hlc.dart';

/// User-facing sync categories (one toggle each).
class SyncCategory {
  static const playStats = 'play_stats';
  static const favorites = 'favorites';
  static const suggestless = 'suggestless';
  static const hidden = 'hidden';
  static const playlists = 'playlists';
  static const mergedSongs = 'merged_songs';
  static const settings = 'settings';
  static const artistArt = 'artist_art';
  static const albumArt = 'album_art';
  static const queueHistory = 'queue_history';
  static const currentQueue = 'current_queue';

  static const List<String> all = [
    playStats,
    favorites,
    suggestless,
    hidden,
    playlists,
    mergedSongs,
    settings,
    artistArt,
    albumArt,
    queueHistory,
    currentQueue,
  ];
}

/// Settings keys that travel in the encrypted payload.
final List<String> kSyncableSettingsKeys = List.unmodifiable(
  (runCoreCommand('sync_settings', {})['keys'] as List).cast<String>(),
);

/// Value store for synced settings (values live outside the sync DBs).
abstract class SettingsAccess {
  Future<Object?> read(String key);
  Future<void> write(String key, Object value);
}

class PrefsSettingsAccess implements SettingsAccess {
  @override
  Future<Object?> read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.get(key);
  }

  @override
  Future<void> write(String key, Object value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value is bool) {
      await prefs.setBool(key, value);
    } else if (value is int) {
      await prefs.setInt(key, value);
    } else if (value is double) {
      await prefs.setDouble(key, value);
    } else if (value is String) {
      await prefs.setString(key, value);
    } else if (value is List) {
      await prefs.setStringList(key, value.map((e) => '$e').toList());
    }
  }
}

class _Spec {
  final String entity;
  final String category;
  final bool stats;
  const _Spec(this.entity, this.category, this.stats);
}

const List<_Spec> _lwwSpecs = [
  _Spec('favorites', SyncCategory.favorites, false),
  _Spec('suggestless', SyncCategory.suggestless, false),
  _Spec('hidden', SyncCategory.hidden, false),
  _Spec('playlists', SyncCategory.playlists, false),
  _Spec('playlist_songs', SyncCategory.playlists, false),
  _Spec('merged_groups', SyncCategory.mergedSongs, false),
  _Spec('merged_songs', SyncCategory.mergedSongs, false),
  _Spec('artist_art', SyncCategory.artistArt, false),
  _Spec('album_art', SyncCategory.albumArt, false),
  _Spec('queue_snapshots', SyncCategory.queueHistory, false),
];

/// Merged by hand: remote copies are stashed and only applied on a manual sync
/// that prefers the cloud queue, so auto-sync never replaces what is playing.
const _Spec _currentQueueSpec =
    _Spec('current_queue', SyncCategory.currentQueue, false);
const String kStashedQueueKey = 'sync_stashed_remote_queue';

const _Spec _sessionSpec = _Spec('play_sessions', SyncCategory.playStats, true);
const _Spec _eventSpec = _Spec('play_events', SyncCategory.playStats, true);

final List<_Spec> _allSpecs = [
  _sessionSpec,
  _eventSpec,
  ..._lwwSpecs,
  _currentQueueSpec,
];
final Map<String, _Spec> _specByEntity = {
  for (final s in _allSpecs) s.entity: s
};

const Duration kTombstoneRetention = Duration(days: 180);
const int kDeltaPlaintextBudget = 3500 * 1024;

/// One payload plus the bookkeeping needed to clear dirty flags after upload.
class ChangesetBatch {
  final Map<String, dynamic> payload;
  final List<Map> _clears;
  final int recordCount;
  ChangesetBatch._(this.payload, this._clears, this.recordCount);

  bool get isEmpty => recordCount == 0;
}

typedef MergeProgress = void Function(int done, int total);

class MergeResult {
  final int total;
  final int skippedCategories;
  const MergeResult(this.total, this.skippedCategories);
}

/// Local-only changeset engine: builds deltas/snapshots from dirty rows and
/// merges remote payloads under the rules in plan_sync.md sec 1.5. No network.
class Changeset {
  final Database stats;
  final Database userData;
  final String deviceId;
  final String deviceName;
  final SettingsAccess settings;
  final int Function() nowMs;

  Changeset({
    required this.stats,
    required this.userData,
    required this.deviceId,
    this.deviceName = '',
    SettingsAccess? settings,
    int Function()? nowMs,
  })  : settings = settings ?? PrefsSettingsAccess(),
        nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  static bool _on(Set<String>? cats, String c) =>
      cats == null || cats.contains(c);

  static String entityCategory(String entity) =>
      _specByEntity[entity]?.category ?? '';

  // ------------------------------------------------------------------ build

  /// Dirty rows/tombstones/settings for [categories], split into payloads of
  /// at most [maxBytes] of JSON each. Empty list when nothing is dirty.
  Future<List<ChangesetBatch>> buildDeltas({
    Set<String>? categories,
    int maxBytes = kDeltaPlaintextBudget,
  }) async {
    return _buildPayloads('delta', categories, maxBytes: maxBytes);
  }

  /// Full current state of [categories]; tombstones older than 180 days are
  /// dropped.
  Future<ChangesetBatch> buildSnapshot({Set<String>? categories}) async =>
      (await _buildPayloads('snapshot', categories)).single;

  Future<List<ChangesetBatch>> _buildPayloads(
    String kind,
    Set<String>? categories, {
    int? maxBytes,
  }) async {
    final preferences = <String, Object?>{};
    if (_on(categories, SyncCategory.settings)) {
      for (final key in kSyncableSettingsKeys) {
        if (await settings.read(key) case final value?) {
          preferences[key] = value;
        }
      }
    }
    final reply = await userData.buildSyncPayloads(stats, {
      'kind': kind,
      'max_bytes': maxBytes != null && maxBytes < 0 ? 0 : maxBytes,
      'rows': [],
      'device_id': deviceId,
      'device_name': deviceName,
      'categories': (categories ?? SyncCategory.all).toList(),
      'now_ms': nowMs(),
      'stats_clock': {'hlc': Hlc.instance.now()},
      'data_clock': {'hlc': Hlc.instance.now()},
      'settings': preferences,
    });
    return [
      for (final batch in (reply['batches'] as List).cast<Map>())
        ChangesetBatch._(
          (batch['payload'] as Map).cast<String, dynamic>(),
          (batch['clears'] as List).cast<Map>(),
          batch['count'] as int,
        ),
    ];
  }

  Future<Map<String, Object?>> _store(
    Database db,
    String op, [
    Map<String, Object?> fields = const {},
  ]) =>
      db.coreCommand('sync_store', {'op': op, ...fields});

  List<String> _entities(bool isStats, Set<String>? categories) => [
        for (final s in _allSpecs)
          if (s.stats == isStats && _on(categories, s.category)) s.entity,
      ];

  /// Clears dirty only when the row still has the clock captured for upload.
  Future<void> markPushed(ChangesetBatch batch) async {
    if (batch._clears.isEmpty) return;
    await userData.acknowledgeSyncPayload(stats, {'clears': batch._clears});
  }

  Future<void> markAllDirty({Set<String>? categories}) async {
    for (final isStats in [true, false]) {
      await _store(isStats ? stats : userData, 'mark', {
        'entities': _entities(isStats, categories),
        'hlc': Hlc.instance.now(),
      });
    }
    if (_on(categories, SyncCategory.settings)) {
      for (final key in kSyncableSettingsKeys) {
        if (await settings.read(key) == null) continue;
        await _store(
            userData, 'setting_dirty', {'key': key, 'hlc': Hlc.instance.now()});
      }
    }
  }

  Future<void> gcTombstones() async {
    final cutoff = (nowMs() - kTombstoneRetention.inMilliseconds) << 16;
    for (final db in [stats, userData]) {
      await _store(db, 'gc', {'hlc': cutoff});
    }
  }

  // ------------------------------------------------------------------ merge

  /// Merges synced rows cleanly into the library and stats databases.
  Future<MergeResult> merge(
    Map<String, dynamic> payload, {
    Set<String>? categories,
    MergeProgress? onProgress,
  }) =>
      _apply(
        payload,
        categories: categories,
        onProgress: onProgress,
      );

  Future<MergeResult> _apply(
    Map<String, dynamic> payload, {
    required Set<String>? categories,
    required MergeProgress? onProgress,
    bool bulk = false,
  }) async {
    final reply = await userData.applySyncPayload(stats, {
      'payload': payload,
      'device': deviceId,
      'categories': categories?.toList(),
      'bulk': bulk,
      'now_ms': nowMs(),
      if (!bulk && _on(categories, SyncCategory.currentQueue))
        'stashed_queue': await settings.read(kStashedQueueKey),
    });
    Hlc.instance.observe(reply['max_hlc'] as int);
    if ((reply['learned_identities'] as int) != 0) {
      SongIdentityRepository.generation++;
    }
    final total = reply['total'] as int;
    final done = reply['done'] as int;
    onProgress?.call(done, total);
    if (reply['queue'] case final Map queue) {
      await settings.write(kStashedQueueKey, jsonEncode(queue));
    }
    final pendingSettings = (reply['settings'] as List).cast<Map>();
    await _mergeSettings(pendingSettings);
    if (pendingSettings.isNotEmpty) {
      onProgress?.call(done + pendingSettings.length, total);
    }
    return MergeResult(total, 0);
  }

  /// Replaces the local current queue with the newest stashed cloud copy.
  /// Returns the applied queue, or null when there was nothing to apply.
  Future<Map<String, dynamic>?> applyStashedQueue() async {
    final raw = await settings.read(kStashedQueueKey);
    if (raw is! String || raw.isEmpty) return null;
    Map rec;
    Map<String, dynamic> queue;
    try {
      rec = jsonDecode(raw) as Map;
      // Already applied: only the clock is kept, so an older copy arriving
      // later (e.g. inside a compacted snapshot) is not stashed again.
      if (rec['queue_json'] is! String) return null;
      queue = Map<String, dynamic>.from(jsonDecode(rec['queue_json']) as Map);
    } catch (_) {
      await settings.write(kStashedQueueKey, '');
      return null;
    }
    final remoteHlc = (rec['hlc'] as num?)?.toInt() ?? 0;
    final result = await _store(userData, 'apply_queue', {'record': rec});
    if (result['applied'] != true) {
      await settings.write(kStashedQueueKey, jsonEncode({'hlc': remoteHlc}));
      return null;
    }
    await settings.write(kStashedQueueKey, jsonEncode({'hlc': rec['hlc']}));
    return queue;
  }

  Future<void> _mergeSettings(List<Map> items) async {
    for (final rec in items) {
      final key = rec['key'] as String?;
      final value = rec['value'];
      if (key == null || value == null) continue;
      final hlc = (rec['hlc'] as num?)?.toInt() ?? 0;
      final check = await _store(userData, 'setting_can_apply', {
        'key': key,
        'hlc': hlc,
      });
      if (check['apply'] != true) continue;
      await settings.write(key, value);
      await _store(userData, 'setting_write', {'key': key, 'hlc': hlc});
    }
  }

  // ------------------------------------------------------------- bulk paths

  /// Fast path for "set up as new device": plain batched inserts into tables
  /// that [wipe] just emptied. No per-row lookups; everything lands clean.
  Future<MergeResult> bulkImport(
    Map<String, dynamic> payload, {
    Set<String>? categories,
    MergeProgress? onProgress,
  }) =>
      _apply(payload,
          categories: categories, onProgress: onProgress, bulk: true);

  /// Deletes all synced rows, tombstones and setting metadata of [categories]
  /// (for "replace this device with cloud"). Setting values are left alone and
  /// get overwritten by the import.
  Future<void> wipe({Set<String>? categories}) async {
    for (final isStats in [true, false]) {
      await _store(isStats ? stats : userData, 'wipe', {
        'entities': [
          ..._entities(isStats, categories),
          if (!isStats && _on(categories, SyncCategory.settings)) 'settings',
        ],
      });
    }
  }
}
