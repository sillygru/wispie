import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/song.dart';
import 'database_service.dart';
import 'storage_service.dart';

class IdentityReport {
  final Map<String, String> moves;
  final int hashed;
  final bool cancelled;

  const IdentityReport(
      {this.moves = const {}, this.hashed = 0, this.cancelled = false});

  bool get changedUserData => moves.isNotEmpty;
}

class IdentityRunOptions {
  final bool force;
  final void Function(int done, int total)? onProgress;
  final bool Function()? isCancelled;

  const IdentityRunOptions(
      {this.force = false, this.onProgress, this.isCancelled});
}

/// Schedules batches of the shared core's filesystem and database work.
class SongIdentityService {
  SongIdentityService._();
  static final SongIdentityService instance = SongIdentityService._();

  Future<IdentityReport>? _active;
  bool _indexed = false;
  bool _learned = false;

  bool get isRunning => _active != null;

  void noteLearnedNames() => _learned = true;

  Future<void> reconcileLearnedNames() async {
    if (!_learned) return;
    _learned = false;
    try {
      await reconcileFromLibrary();
    } catch (_) {
      _learned = true;
      rethrow;
    }
  }

  Future<void> ensureIndexed() async {
    if (_active case final current?) await current;
    if (!_indexed) await reconcileFromLibrary();
  }

  Future<IdentityReport> reconcileFromLibrary() async =>
      reconcile(await DatabaseService.instance.getAllSongs());

  Future<IdentityReport> reconcile(List<Song> songs,
      {IdentityRunOptions? options}) {
    final prior = _active;
    if (prior != null) {
      return prior.then((_) => reconcile(songs, options: options));
    }
    return _active =
        _reconcile(songs, options).whenComplete(() => _active = null);
  }

  Future<IdentityReport> _reconcile(
      List<Song> songs, IdentityRunOptions? options) async {
    final library = DatabaseService.instance;
    final db = await library.userDataDb;
    final paths = <String, String>{
      for (final song in songs)
        if (song.isLocal && song.url.isNotEmpty) song.filename: song.url,
    };
    final files = paths.entries.toList(growable: false);
    final present = <String>[];
    var hashed = 0;
    const batchSize = 64;
    options?.onProgress?.call(0, files.length);
    for (var start = 0; start < files.length; start += batchSize) {
      if (options?.isCancelled?.call() == true) {
        return IdentityReport(hashed: hashed, cancelled: true);
      }
      final stop = min(start + batchSize, files.length);
      final result = await db.coreCommand('identity', {
        'op': 'scan',
        'force': options?.force ?? false,
        'files': [
          for (var i = start; i < stop; i++) [files[i].key, files[i].value],
        ],
      });
      present.addAll((result['present'] as List).cast<String>());
      hashed += result['hashed'] as int;
      options?.onProgress?.call(stop, files.length);
    }
    if (options?.isCancelled?.call() == true) {
      return IdentityReport(hashed: hashed, cancelled: true);
    }
    final folders = await StorageService().getMusicFolders();
    final readable = await Future.wait([
      for (final folder in folders)
        if (folder['path'] case final String path when path.isNotEmpty)
          Directory(path).exists(),
    ]);
    final complete = readable.isNotEmpty && readable.every((exists) => exists);
    final moves =
        await library.reconcileSongIdentity(present, complete: complete);
    _indexed = complete && files.isNotEmpty;
    if (moves.isNotEmpty) {
      debugPrint('Song identity: followed ${moves.length} renamed files');
    }
    return IdentityReport(moves: moves, hashed: hashed);
  }
}
