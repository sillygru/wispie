import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../providers/providers.dart';
import '../providers/queue_history_provider.dart';
import '../providers/sorted_songs_provider.dart';
import 'color_extraction_service.dart';

/// Keeps the splash up until Home can appear whole.
///
/// Home builds behind it as usual, so its list, sections, covers, player bar
/// and colours land in one frame instead of arriving on top of each other.
///
/// On phones the native splash hands over to StartupSplash, which stays while
/// [covered] is true. Desktop has no splash and just waits.
abstract final class StartupGate {
  /// A slow phone or a huge library shows what it has by then.
  static const Duration _dataLimit = Duration(milliseconds: 1600);
  static const Duration _coverLimit = Duration(milliseconds: 400);
  static const Duration _coverPoll = Duration(milliseconds: 16);

  /// Shorter than this, the splash reads as a flicker.
  static const Duration _splashMinimum = Duration(milliseconds: 600);
  static const Duration _splashDecodeLimit = Duration(milliseconds: 300);

  static const ImageProvider splashGhost =
      AssetImage('assets/splash/ghost.png');
  static const ImageProvider splashWord = AssetImage('assets/splash/word.png');

  static bool get _hasSplash =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  static final ValueNotifier<bool> _covered = ValueNotifier(false);
  static ValueListenable<bool> get covered => _covered;

  /// Call before runApp, and [open] right after it.
  static void hold() {
    _covered.value = _hasSplash;
    WidgetsBinding.instance.deferFirstFrame();
  }

  static Future<void> open(ProviderContainer container) async {
    final shown = _hasSplash ? _showSplash() : null;
    try {
      await _homeData(container).timeout(_dataLimit, onTimeout: () {});
      await _covers();
    } on Object catch (error) {
      debugPrint('Startup gate opened early: $error');
    } finally {
      if (shown == null) {
        WidgetsBinding.instance.allowFirstFrame();
      } else {
        await shown;
        _covered.value = false;
      }
    }
  }

  /// Completes once the splash has been up for [_splashMinimum].
  static Future<void> _showSplash() async {
    await Future.wait([_decode(splashGhost), _decode(splashWord)])
        .timeout(_splashDecodeLimit, onTimeout: () => const []);
    WidgetsBinding.instance.allowFirstFrame();
    await Future<void>.delayed(_splashMinimum);
  }

  static Future<void> _decode(ImageProvider image) {
    final done = Completer<void>();
    final stream = image.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    void finish() {
      if (!done.isCompleted) done.complete();
      stream.removeListener(listener);
    }

    listener = ImageStreamListener(
      (info, _) {
        info.dispose();
        finish();
      },
      onError: (_, __) => finish(),
    );
    stream.addListener(listener);
    return done.future;
  }

  static Future<void> _homeData(ProviderContainer container) async {
    // First, because hidden songs decide what the library holds.
    await container.read(userDataProvider.notifier).firstLoad;
    await container.read(songsProvider.future);
    await Future.wait([
      container.read(lastPlayedTimestampsProvider.future),
      container.read(queueHistoryProvider.future),
      _homeOrder(container),
      _player(container),
    ]);
  }

  static Future<void> _homeOrder(ProviderContainer container) async {
    final order = container.listen(
      sortedSongsProvider(SongSortOrder.playCount).future,
      (_, __) {},
    );
    try {
      await order.read();
    } finally {
      order.close();
    }
  }

  /// The restored queue, and the theme its cover gives the app.
  static Future<void> _player(ProviderContainer container) async {
    final songs = await container.read(songsProvider.future);
    final manager = container.read(audioPlayerManagerProvider);
    // A second call waits for the restore the shell started and does nothing.
    await manager.init(songs, autoSelect: true);
    if (manager.queueNotifier.value.isEmpty) return;

    final current = manager.currentSongNotifier;
    if (current.value == null) {
      final arrived = Completer<void>();
      void check() {
        if (current.value != null && !arrived.isCompleted) arrived.complete();
      }

      current.addListener(check);
      // The gate stops waiting at its limit; this listener must go too.
      await arrived.future.timeout(_dataLimit, onTimeout: () {});
      current.removeListener(check);
    }
    await ColorExtractionService.extractPaletteForCover(
      current.value?.coverUrl,
    );
  }

  /// Covers start decoding as soon as Home is laid out behind the splash.
  static Future<void> _covers() async {
    await WidgetsBinding.instance.endOfFrame;
    final waited = Stopwatch()..start();
    while (PaintingBinding.instance.imageCache.pendingImageCount > 0 &&
        waited.elapsed < _coverLimit) {
      await Future<void>.delayed(_coverPoll);
    }
    // Lets the last of them into the tree.
    await WidgetsBinding.instance.endOfFrame;
  }
}
