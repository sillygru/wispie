import 'dart:isolate';
import 'dart:typed_data';

import '../../data/rust/native_command.dart';
import '../../data/rust/wispie_core.dart';
import '../../models/song.dart';
import '../../services/media_decode_gate.dart';

enum AudioShareMode { ask, original, mp3 }

typedef AudioShareFile = ({String path, int size, bool convert});

Future<List<AudioShareFile>> planAudioShare(
  List<String> paths,
  List<Song> songs,
  AudioShareMode mode,
) {
  final tracks = [
    for (var i = 0; i < songs.length; i++)
      {'path': paths[i], 'durationMs': songs[i].duration?.inMilliseconds},
  ];
  return Isolate.run(() {
    final reply = runCoreCommand('audio_share', {
      'op': 'plan',
      'mode': mode.name,
      'tracks': tracks,
    });
    final files = (reply['files'] as List).cast<Map<String, dynamic>>();
    return [
      for (var i = 0; i < paths.length; i++)
        (
          path: paths[i],
          size: files[i]['size'] as int,
          convert: files[i]['convert'] as bool,
        ),
    ];
  });
}

Future<Map<int, Uint8List>> convertAudioShare(List<AudioShareFile> files) {
  return MediaDecodeGate.run(
    () => Isolate.run(() {
      final result = <int, Uint8List>{};
      var encodedBytes = 0;
      for (var i = 0; i < files.length; i++) {
        if (!files[i].convert) continue;
        Uint8List? bytes;
        String? error;
        final code = WispieCore.run(
          {
            'command': 'audio_share',
            'op': 'convert',
            'path': files[i].path,
            'encodedBytes': encodedBytes,
          },
          onEvent: (kind, payload) {
            if (kind == WispieCore.eventError) error = payload;
          },
          onBytes: (value) => bytes = value,
        );
        final output = bytes;
        if (code != 0 || output == null) {
          throw StateError('MP3 encoding failed: ${error ?? 'code $code'}');
        }
        if (output.isEmpty || output.length >= files[i].size) continue;
        result[i] = output;
        encodedBytes += output.length;
      }
      return result;
    }),
    priority: MediaDecodePriority.high,
  );
}
