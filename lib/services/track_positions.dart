import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../data/rust/native_command.dart';
import '../models/song.dart';
import 'debug_sandbox.dart';

typedef TrackPosition = ({int disc, int track});

/// Where each song sits on its album, read from the file's own tags.
///
/// The library index does not hold track numbers, so they are read in the
/// background the first time an order needs them and kept on disk.
class TrackPositions {
  TrackPositions._();

  static final TrackPositions instance = TrackPositions._();

  static const String _fileName = 'track_positions.json';
  static const int _batchSize = 80;

  /// Sorts after every numbered track.
  static const int unnumbered = 1 << 20;

  /// Bumped when newly read positions can change an order.
  final ValueNotifier<int> revision = ValueNotifier(0);

  /// Filename to modified time, disc and track.
  final Map<String, (double, int, int)> _known = {};
  final Map<String, Song> _wanted = {};

  /// Could not be read; left out of the saved file so the next start retries.
  final Set<String> _failed = {};
  bool _loaded = false;
  bool _running = false;

  TrackPosition of(Song song) {
    final entry = _known[song.filename];
    if (entry == null || entry.$1 != (song.mtime ?? 0)) {
      return (disc: 1, track: unnumbered);
    }
    return (disc: entry.$2, track: entry.$3);
  }

  /// Reads whatever is not known yet; [revision] reports when it is.
  void request(Iterable<Song> songs) {
    for (final song in songs) {
      if (song.isRemote || song.url.isEmpty) continue;
      if (_known[song.filename]?.$1 == (song.mtime ?? 0)) continue;
      _wanted[song.filename] = song;
    }
    if (_running || _wanted.isEmpty) return;
    _running = true;
    // Never inside the build that asked.
    Timer.run(_run);
  }

  Future<void> _run() async {
    try {
      final file = File(p.join((await getSupportDirectory()).path, _fileName));
      if (!_loaded) {
        await _load(file);
        _loaded = true;
        _wanted.removeWhere(
          (name, song) => _known[name]?.$1 == (song.mtime ?? 0),
        );
        if (_known.isNotEmpty) revision.value++;
      }
      if (_wanted.isEmpty) return;
      while (_wanted.isNotEmpty) {
        final batch = _wanted.values.take(_batchSize).toList();
        final paths = [for (final song in batch) song.url];
        final positions = await Isolate.run(() => _read(paths));
        for (var i = 0; i < batch.length; i++) {
          final song = batch[i];
          final position = positions[i];
          _known[song.filename] =
              (song.mtime ?? 0, position?.$1 ?? 1, position?.$2 ?? unnumbered);
          if (position == null) {
            _failed.add(song.filename);
          } else {
            _failed.remove(song.filename);
          }
          _wanted.remove(song.filename);
        }
      }
      revision.value++;
      final rows = <String, Object?>{
        for (final entry in _known.entries)
          if (!_failed.contains(entry.key))
            entry.key: [entry.value.$1, entry.value.$2, entry.value.$3],
      };
      await file.writeAsString(await compute(jsonEncode, rows));
    } catch (error) {
      debugPrint('Track positions unavailable: $error');
    } finally {
      _running = false;
    }
  }

  Future<void> _load(File file) async {
    if (!await file.exists()) return;
    try {
      final saved = await compute<String, dynamic>(
        jsonDecode,
        await file.readAsString(),
      ) as Map;
      for (final entry in saved.entries) {
        final values = entry.value as List;
        _known[entry.key as String] = (
          (values[0] as num).toDouble(),
          values[1] as int,
          values[2] as int,
        );
      }
    } on Object {
      // A damaged cache is simply read again from the files.
      _known.clear();
    }
  }

  static List<(int, int)?> _read(List<String> paths) => [
        for (final path in paths) _readOne(path),
      ];

  static (int, int)? _readOne(String path) {
    try {
      final tags = runCoreCommand('file_workflow', {
        'op': 'read_extra_tags',
        'path': path,
      })['tags'] as Map;
      return (_number(tags['disc']) ?? 1, _number(tags['track']) ?? unnumbered);
    } on Object {
      return null;
    }
  }

  /// "4/7" and "04" are both the fourth.
  static int? _number(Object? tag) =>
      int.tryParse(RegExp(r'\d+').firstMatch('${tag ?? ''}')?.group(0) ?? '');
}
