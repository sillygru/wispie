import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../data/rust/native_command.dart';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../domain/services/cache_policy.dart';
import 'backup_manifest.dart';
import 'wispie_cache.dart';
import 'storage_service.dart';
import 'database_service.dart';
import 'wispie_paths.dart';
import 'import_options.dart';
import 'library_repair_service.dart';
import 'song_identity_service.dart';
import '../models/song.dart';
import '../models/shuffle_config.dart';
import '../data/repositories/search_index_repository.dart';

export 'backup_manifest.dart' show BackupContentType;

class BackupOptions {
  final Set<BackupContentType> contentTypes;

  BackupOptions({Set<BackupContentType>? contentTypes})
      : contentTypes = contentTypes ??
            {
              BackupContentType.userStats,
              BackupContentType.userData,
            };

  bool get includeUserStats =>
      contentTypes.contains(BackupContentType.userStats);
  bool get includeUserData => contentTypes.contains(BackupContentType.userData);
  bool get includeUserSettings =>
      contentTypes.contains(BackupContentType.userSettings);
  bool get includeCoverCache =>
      contentTypes.contains(BackupContentType.coverCache);
  bool get includeLibraryCache =>
      contentTypes.contains(BackupContentType.libraryCache);
  bool get includeSearchIndex =>
      contentTypes.contains(BackupContentType.searchIndex);
  bool get includeWaveformCache =>
      contentTypes.contains(BackupContentType.waveformCache);
  bool get includeColorCache =>
      contentTypes.contains(BackupContentType.colorCache);
  bool get includeLyricsCache =>
      contentTypes.contains(BackupContentType.lyricsCache);
  bool get includeArtistArtCache =>
      contentTypes.contains(BackupContentType.artistArtCache);
  bool get includeAlbumArtCache =>
      contentTypes.contains(BackupContentType.albumArtCache);
}

class BackupDiff {
  final int songCountDiff;
  final int statsRowsDiff;
  final int sizeBytesDiff;

  BackupDiff({
    required this.songCountDiff,
    required this.statsRowsDiff,
    required this.sizeBytesDiff,
  });
}

class BackupInfo {
  final int number;
  final DateTime timestamp;
  final String filename;
  final File file;
  final int sizeBytes;

  BackupInfo({
    required this.number,
    required this.timestamp,
    required this.filename,
    required this.file,
    required this.sizeBytes,
  });

  String get formattedSize {
    if (sizeBytes < 1024) {
      return '${sizeBytes}B';
    }
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)}KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  }

  String get displayName {
    return _formatDateTime(timestamp);
  }

  String _formatDateTime(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    final month = months[dt.month - 1];
    final day = dt.day;
    final year = dt.year;
    final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
    final minute = dt.minute.toString().padLeft(2, '0');
    final amPm = dt.hour >= 12 ? 'PM' : 'AM';

    return '$month $day, $year at $hour:$minute $amPm';
  }
}

class BackupService {
  static const String backupsDirName = 'backups';
  static const String statsDbName = 'wispie_stats.db';
  static const String dataDbName = 'wispie_data.db';
  static BackupService? _instance;
  static BackupService get instance => _instance ??= BackupService._();
  BackupService._();

  Future<Directory> get backupsDir async {
    final appDir = await getWispieHomeDirectory();
    final backupsDir = Directory(p.join(appDir.path, backupsDirName));
    if (!await backupsDir.exists()) {
      await backupsDir.create(recursive: true);
    }
    return backupsDir;
  }

  Future<List<BackupInfo>> getBackupsList() async {
    try {
      final dir = await backupsDir;
      final files = await dir
          .list()
          .where((entity) => entity is File && entity.path.endsWith('.zip'))
          .cast<File>()
          .toList();

      final backups = <BackupInfo>[];
      for (final file in files) {
        final filename = p.basename(file.path);
        final backupInfo = _parseBackupFilename(filename);
        if (backupInfo != null) {
          final stat = await file.stat();
          final number = backupInfo.keys.first;
          final timestamp = backupInfo.values.first;
          backups.add(BackupInfo(
            number: number,
            timestamp: timestamp,
            filename: filename,
            file: file,
            sizeBytes: stat.size,
          ));
        }
      }

      backups.sort((a, b) => b.number.compareTo(a.number));
      return backups;
    } catch (e) {
      debugPrint('Error getting backups list: $e');
      return [];
    }
  }

  Map<int, DateTime>? _parseBackupFilename(String filename) {
    final regex =
        RegExp(r'^(\d+)_(\d{4})_(\d{2})_(\d{2})_(\d{2})-(\d{2})\.zip$');
    final match = regex.firstMatch(filename);

    if (match == null) return null;

    try {
      final number = int.parse(match.group(1)!);
      final year = int.parse(match.group(2)!);
      final month = int.parse(match.group(3)!);
      final day = int.parse(match.group(4)!);
      final hour = int.parse(match.group(5)!);
      final minute = int.parse(match.group(6)!);

      final timestamp = DateTime(year, month, day, hour, minute);
      return {number: timestamp};
    } catch (e) {
      debugPrint('Error parsing backup filename $filename: $e');
      return null;
    }
  }

  Future<int> _getNextBackupNumber() async {
    final backups = await getBackupsList();
    if (backups.isEmpty) return 1;
    return backups.first.number + 1;
  }

  /// The content types used for automatic backups.
  /// The content types used for automatic backups.
  Future<BackupOptions> defaultBackupOptions() async {
    final types = await StorageService().loadAutoBackupContentTypes();
    return BackupOptions(contentTypes: types);
  }

  Future<Map<String, String>> _backupPaths(String appDir) async {
    final cache = WispieCache.instance;
    return {
      'stats_db': p.join(appDir, statsDbName),
      'data_db': p.join(appDir, dataDbName),
      'covers': (await cache.directory(CacheBucket.covers)).path,
      'blurred': (await cache.directory(CacheBucket.blurred)).path,
      'notification': (await cache.directory(CacheBucket.notification)).path,
      'lyrics': (await cache.directory(CacheBucket.lyrics)).path,
      'waveforms': (await cache.directory(CacheBucket.waveforms)).path,
      'palette': (await cache.paletteIndexFile()).path,
      'library': p.join(appDir, 'cached_songs.json'),
      'index': p.join(appDir, 'wispie_search_index.db'),
    };
  }

  Future<Map<String, dynamic>> _backupWorkflow(Map<String, Object?> request) =>
      compute((message) => runCoreCommand('backup_workflow', message), request);

  Future<void> _stageBackup(BackupOptions options, Directory stagingDir) async {
    final database = DatabaseService.instance;
    final storage = StorageService();
    final documents = <String, Object?>{};
    if (options.includeUserStats || options.includeUserData) {
      await database.init();
      await SongIdentityService.instance.ensureIndexed();
    }
    if (options.includeUserStats) {
      documents['songs'] = [
        for (final song in await database.getAllSongs()) song.toJson(),
      ];
      documents['stats'] = await database.getFunStats();
      documents['merged'] = (await database.getMergedSongGroups()).map(
        (id, group) => MapEntry(id, {
          'filenames': group.filenames,
          'priorityFilename': group.priorityFilename,
        }),
      );
      final queue = await database.exportQueueHistory();
      if (queue.isNotEmpty) documents['queue'] = queue;
    }
    if (options.includeUserData) {
      documents['user'] = await storage.loadUserData();
      documents['shuffle'] = await storage.loadShuffleState();
      documents['playback'] = await storage.loadPlaybackState();
    }
    if (options.includeUserSettings) {
      final settings = await storage.exportAppSettings();
      if (settings.isNotEmpty) documents['settings'] = settings;
    }
    await _backupWorkflow({
      'op': 'stage',
      'root': stagingDir.path,
      'selected': [for (final type in options.contentTypes) type.name],
      'paths': await _backupPaths((await getWispieDirectory()).path),
      'documents': documents,
      'exported_at': DateTime.now().toIso8601String(),
    });
  }

  Future<String> createBackup([BackupOptions? options]) async {
    options ??= await defaultBackupOptions();

    try {
      final dir = await backupsDir;
      final backupNumber = await _getNextBackupNumber();
      final now = DateTime.now();

      final backupFilename =
          '${backupNumber.toString().padLeft(3, '0')}_${now.year.toString().padLeft(4, '0')}_${now.month.toString().padLeft(2, '0')}_${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}-${now.minute.toString().padLeft(2, '0')}.zip';
      final backupPath = p.join(dir.path, backupFilename);

      final tempDir = await Directory.systemTemp.createTemp('gru_backup_');
      final dataDir = Directory(p.join(tempDir.path, 'data'));
      await dataDir.create(recursive: true);

      try {
        await _stageBackup(options, dataDir);

        await _archiveOperation('create', dataDir.path, backupPath);

        return backupFilename;
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    } catch (e) {
      debugPrint('Error creating backup: $e');
      rethrow;
    }
  }

  Future<void> exportUserData({BackupOptions? options}) async {
    options ??= await defaultBackupOptions();

    final tempDir = await getTemporaryDirectory();
    final exportDir = await tempDir.createTemp('wispie_export_');
    final stage = Directory(p.join(exportDir.path, 'data'));
    final zipPath = p.join(exportDir.path, 'wispie_export.zip');

    try {
      await stage.create();
      await _stageBackup(options, stage);
      await _archiveOperation('create', stage.path, zipPath);

      final bytes = await File(zipPath).readAsBytes();
      final xFile = XFile.fromData(
        bytes,
        name: p.basename(zipPath),
        mimeType: 'application/zip',
      );
      await SharePlus.instance.share(
        ShareParams(files: [xFile], text: 'wispie Export'),
      );
    } finally {
      if (await exportDir.exists()) {
        await exportDir.delete(recursive: true);
      }
    }
  }

  Future<Map<String, dynamic>> _archiveOperation(String op, String source,
          [String? destination]) =>
      compute(
        (request) => runCoreCommand('backup_archive', request),
        {
          'op': op,
          'source': source,
          if (destination != null) 'destination': destination,
        },
      );

  Future<String> _extractArchive(File zipFile, Directory target) async {
    final result =
        await _archiveOperation('extract', zipFile.path, target.path);
    return result['root'] as String;
  }

  /// Prompts for a backup archive and validates it.
  ///
  /// Returns null when the user cancels the picker. The caller owns the
  /// extracted content afterwards and must pass the result to either
  /// [performImport] or [discardValidation].
  Future<Map<String, dynamic>?> pickAndValidateBackup() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );

    final pickedPath = picked?.path;
    if (pickedPath == null || pickedPath.isEmpty) return null;

    return validateBackupFile(File(pickedPath));
  }

  /// Extracts [file] and reports what it actually contains.
  ///
  /// Detection is authoritative: `metadata.json` is only a hint, because it can
  /// disagree with the archive (older versions, hand-edited archives).
  Future<Map<String, dynamic>> validateBackupFile(File file) async {
    final tempDir = await getTemporaryDirectory();
    final decodeDir = await tempDir.createTemp('wispie_import_');

    try {
      final contentPath = await _extractArchive(file, decodeDir);

      final contents = await _archiveOperation('inspect', contentPath);

      final cacheFlags = await _backupWorkflow({
        'op': 'cache_flags',
        'root': contentPath,
      });

      final validation = <String, dynamic>{
        'valid': true,
        'importPath': contentPath,
        'extractRoot': decodeDir.path,
        ...contents,
        'hasCoverCache': cacheFlags['coverCache'],
        'hasLibraryCache': cacheFlags['libraryCache'],
        'hasSearchIndex': cacheFlags['searchIndex'],
        'hasWaveformCache': cacheFlags['waveformCache'],
        'hasColorCache': cacheFlags['colorCache'],
        'hasLyricsCache': cacheFlags['lyricsCache'],
      };

      final hasAnything = validation.entries
          .where((e) => e.key.startsWith('has'))
          .any((e) => e.value == true);
      if (!hasAnything) {
        throw Exception('Invalid backup: no restorable content found');
      }

      return validation;
    } catch (e) {
      if (await decodeDir.exists()) await decodeDir.delete(recursive: true);
      rethrow;
    }
  }

  /// Deletes the content extracted by [validateBackupFile] when the user backs
  /// out of the import dialog.
  Future<void> discardValidation(Map<String, dynamic>? validation) async {
    final root = validation?['extractRoot'] as String?;
    if (root == null) return;
    try {
      final dir = Directory(root);
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e) {
      debugPrint('Error cleaning up import temp files: $e');
    }
  }

  Set<ImportDataCategory> getAvailableCategories(
      Map<String, dynamic> validation) {
    final categories = <ImportDataCategory>{};

    if (validation['hasSongsJson'] == true) {
      categories.add(ImportDataCategory.songs);
    }
    if (validation['hasShuffleStateJson'] == true) {
      categories.add(ImportDataCategory.shuffleState);
    }
    if (validation['hasPlaybackStateJson'] == true) {
      categories.add(ImportDataCategory.playbackState);
    }
    if (validation['hasQueueHistoryJson'] == true) {
      categories.add(ImportDataCategory.queueHistory);
    }
    if (validation['hasAppSettingsJson'] == true) {
      categories.add(ImportDataCategory.themeSettings);
      categories.add(ImportDataCategory.scannerSettings);
      categories.add(ImportDataCategory.playbackSettings);
      categories.add(ImportDataCategory.uiSettings);
      categories.add(ImportDataCategory.backupSettings);
    }
    // Merged groups are only restorable from the database table; the JSON copy
    // is informational.
    if (validation['hasMergedGroups'] == true) {
      categories.add(ImportDataCategory.mergedGroups);
    }

    if (validation['hasFavorites'] == true) {
      categories.add(ImportDataCategory.favorites);
    }
    if (validation['hasSuggestless'] == true) {
      categories.add(ImportDataCategory.suggestless);
    }
    if (validation['hasHidden'] == true) {
      categories.add(ImportDataCategory.hidden);
    }
    if (validation['hasPlaylists'] == true) {
      categories.add(ImportDataCategory.playlists);
    }
    if (validation['hasRecommendations'] == true) {
      categories.add(ImportDataCategory.recommendations);
    }
    if (validation['hasUserdata'] == true) {
      categories.add(ImportDataCategory.userdata);
    }
    if (validation['hasPlayHistory'] == true) {
      categories.add(ImportDataCategory.playHistory);
    }

    if (validation['hasCoverCache'] == true) {
      categories.add(ImportDataCategory.coverCache);
    }
    if (validation['hasLibraryCache'] == true) {
      categories.add(ImportDataCategory.libraryCache);
    }
    if (validation['hasSearchIndex'] == true) {
      categories.add(ImportDataCategory.searchIndex);
    }
    if (validation['hasWaveformCache'] == true) {
      categories.add(ImportDataCategory.waveformCache);
    }
    if (validation['hasColorCache'] == true) {
      categories.add(ImportDataCategory.colorCache);
    }
    if (validation['hasLyricsCache'] == true) {
      categories.add(ImportDataCategory.lyricsCache);
    }

    return categories;
  }

  Future<Map<String, dynamic>> _restorePlan(
    String root,
    ImportOptions options, {
    bool fullRestore = false,
    String? statsDbPath,
    String? dataDbPath,
  }) =>
      _backupWorkflow({
        'op': 'restore_plan',
        'root': root,
        'selected': [for (final category in options.categories) category.name],
        'full_restore': fullRestore,
        'replace_databases': fullRestore && options.restoreDatabases,
        'has_stats': statsDbPath != null,
        'has_data': dataDbPath != null,
      });

  Set<String> _playbackFilenames(Object? playback) {
    if (playback is! Map) return const {};
    return {
      if (playback['last_song_filename'] case final String filename) filename,
      for (final key in ['last_effective_queue', 'last_original_queue'])
        if (playback[key] case final List entries)
          for (final entry in entries)
            if (entry is Map && entry['song'] is Map)
              if (entry['song']['filename'] case final String filename)
                filename,
    };
  }

  Map<String, dynamic> _remapPlaybackState(
      Map<String, dynamic> state, Map<String, String?> mapping) {
    if (mapping.isEmpty) return state;

    String? resolve(String? name) =>
        mapping.containsKey(name) ? mapping[name] : name;

    final updated = {
      ...state,
      'last_song_filename': resolve(state['last_song_filename'] as String?),
    };
    for (final key in ['last_effective_queue', 'last_original_queue']) {
      if (state[key] case final List entries) {
        updated[key] = [
          for (final entry in entries)
            if (entry is Map && entry['song'] is Map)
              if (resolve(entry['song']['filename'] as String?)
                  case final name?)
                {
                  ...entry,
                  'song': {...entry['song'] as Map, 'filename': name}
                },
        ];
      }
    }
    return updated;
  }

  Future<void> _applyImport({
    required String importPath,
    String? statsDbPath,
    String? dataDbPath,
    required ImportOptions options,
    required Map<String, dynamic> plan,
    List<Song>? preImportSongs,
    void Function(double progress, String label)? onProgress,
  }) async {
    final storage = StorageService();
    List<Song>? importedRows;
    late Map<String, dynamic> documents;
    Map<String, String?> identityMapping = const {};
    final requireIdentity = plan['replace_databases'] != true;
    for (final step in (plan['steps'] as List).cast<String>()) {
      switch (step) {
        case 'import_rows':
          await DatabaseService.instance.importWithOptions(
            statsDbPath: statsDbPath,
            dataDbPath: dataDbPath,
            options: options,
            identityMapping: identityMapping,
            requireIdentity: requireIdentity,
          );
        case 'read_documents':
          documents = await _backupWorkflow({
            'op': 'read_documents',
            'root': importPath,
            'selected': plan['documents'],
          });
          if (documents['identity'] is Map ||
              dataDbPath != null ||
              statsDbPath != null ||
              documents.containsKey('playback') ||
              documents.containsKey('queue')) {
            if (requireIdentity) {
              await SongIdentityService.instance.ensureIndexed();
            }
            identityMapping =
                await DatabaseService.instance.prepareRestoreSongIdentity(
              identity:
                  (documents['identity'] as Map?)?.cast<String, dynamic>(),
              dataDbPath: dataDbPath,
              backupRoot: importPath,
              filenames: _playbackFilenames(documents['playback']),
              requireIdentity: requireIdentity,
            );
          }
        case 'apply_documents':
          if (documents['songs'] case final List rows) {
            importedRows = [for (final row in rows) Song.fromJson(row)];
          }
          if (documents['shuffle'] case final Map state) {
            await storage.saveShuffleState(
              ShuffleState.fromJson(state.cast<String, dynamic>()).toJson(),
            );
          }
          if (documents['playback'] case final Map state) {
            await storage.savePlaybackState(
              _remapPlaybackState(
                  state.cast<String, dynamic>(), identityMapping),
            );
          }
          if (documents['queue'] case final List rows) {
            await DatabaseService.instance.importQueueHistory(
              rows.cast<Map<String, dynamic>>(),
              identityMapping: identityMapping,
              requireIdentity: requireIdentity,
            );
          }
          if (documents['settings'] case final Map settings) {
            await storage.importSettingsWithOptions(
              settings.cast<String, dynamic>(),
              options,
            );
          }
        case 'close_search_index':
          await SearchIndexRepository().close();
        case 'restore_artifacts':
          await _backupWorkflow({
            'op': 'restore_artifacts',
            'root': importPath,
            'selected': plan['artifacts'],
            'paths': await _backupPaths((await getWispieDirectory()).path),
          });
          WispieCache.instance.invalidateUsage();
        case 'repair_library':
          await LibraryRepairService.instance.repairLibrary(
            preImportSongs: preImportSongs,
            importedRows: importedRows,
            onProgress: onProgress == null
                ? null
                : (value, label) => onProgress(value.clamp(0.0, 0.85), label),
          );
        case 'reconcile_identity':
          await SongIdentityService.instance.reconcileFromLibrary();
        case 'invalidate_search_index':
          await _invalidateSearchIndex();
        default:
          throw StateError('Unknown backup restore step: $step');
      }
    }
    onProgress?.call(1.0, 'Done');
  }

  /// Imports a previously validated archive, then removes the extracted copy.
  Future<void> performImport({
    required Map<String, dynamic> validation,
    required ImportOptions options,
    void Function(double progress, String label)? onProgress,
  }) async {
    try {
      final importPath = validation['importPath'] as String;
      final plan = await _restorePlan(importPath, options);
      final preImportSongs = plan['preserve_library'] as bool
          ? await DatabaseService.instance.getAllSongs()
          : null;

      await _applyImport(
        importPath: importPath,
        plan: plan,
        statsDbPath: validation['statsDbPath'] as String?,
        dataDbPath: validation['dataDbPath'] as String?,
        options: options,
        preImportSongs: preImportSongs,
        onProgress: onProgress,
      );
    } finally {
      await discardValidation(validation);
    }
  }

  Future<void> _invalidateSearchIndex() async {
    try {
      final searchIndexRepo = SearchIndexRepository();
      await searchIndexRepo.close();
      await searchIndexRepo.deleteDatabaseFile();
    } catch (e) {
      debugPrint('Note: Could not delete search index: $e');
    }
  }

  Future<void> restoreFromBackup(
    BackupInfo backupInfo, {
    ImportOptions? options,
    void Function(double progress, String label)? onProgress,
  }) async {
    final importOptions = options ?? ImportOptions.defaultImport;

    try {
      onProgress?.call(0.02, 'Extracting the archive…');
      final tempDir = await Directory.systemTemp.createTemp('gru_restore_');

      try {
        final contentPath = await _extractArchive(backupInfo.file, tempDir);

        final appDir = await getWispieDirectory();

        final contents = await _archiveOperation('inspect', contentPath);
        final statsDbPath = contents['statsDbPath'] as String?;
        final dataDbPath = contents['dataDbPath'] as String?;

        final plan = await _restorePlan(
          contentPath,
          importOptions,
          fullRestore: true,
          statsDbPath: statsDbPath,
          dataDbPath: dataDbPath,
        );
        List<Song>? preImportSongs;
        if (plan['preserve_library'] as bool) {
          try {
            preImportSongs = await DatabaseService.instance.getAllSongs();
          } catch (e) {
            debugPrint('Could not snapshot library before restore: $e');
          }
        }
        if (plan['replace_databases'] as bool) {
          await DatabaseService.instance.close();
          try {
            await _backupWorkflow({
              'op': 'restore_databases',
              'root': contentPath,
              'paths': {
                'stats_db': p.join(appDir.path, statsDbName),
                'data_db': p.join(appDir.path, dataDbName),
              },
              'sources': {
                if (statsDbPath != null) 'stats_db': statsDbPath,
                if (dataDbPath != null) 'data_db': dataDbPath,
              },
            });
          } finally {
            await DatabaseService.instance.init();
          }
        }

        onProgress?.call(0.08, 'Replacing local data…');

        await _applyImport(
          importPath: contentPath,
          statsDbPath: statsDbPath,
          dataDbPath: dataDbPath,
          options: importOptions,
          preImportSongs: preImportSongs,
          plan: plan,
          onProgress: onProgress,
        );
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    } catch (e) {
      debugPrint('Error restoring from backup: $e');
      rethrow;
    }
  }

  Future<void> deleteBackup(BackupInfo backupInfo) async {
    try {
      if (await backupInfo.file.exists()) {
        await backupInfo.file.delete();
      }
    } catch (e) {
      debugPrint('Error deleting backup: $e');
      rethrow;
    }
  }

  Future<BackupDiff> compareBackups(
      BackupInfo oldBackup, BackupInfo newBackup) async {
    final tempDir = await Directory.systemTemp.createTemp('gru_compare_');
    try {
      final oldStats =
          await _archiveOperation('counts', oldBackup.file.path, tempDir.path);
      final newStats =
          await _archiveOperation('counts', newBackup.file.path, tempDir.path);
      return BackupDiff(
        songCountDiff: (newStats['songs'] as int) - (oldStats['songs'] as int),
        statsRowsDiff:
            (newStats['playevents'] as int) - (oldStats['playevents'] as int),
        sizeBytesDiff: newBackup.sizeBytes - oldBackup.sizeBytes,
      );
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  Future<void> exportBackup(BackupInfo backupInfo, String exportPath) async {
    try {
      if (await backupInfo.file.exists()) {
        await backupInfo.file.copy(exportPath);
      }
    } catch (e) {
      debugPrint('Error exporting backup: $e');
      rethrow;
    }
  }
}
