import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:video_player/video_player.dart';

import '../../../domain/services/video_sync_policy.dart';
import '../../../l10n/l10n.dart';
import '../../../models/song.dart';
import '../../../services/audio_player_manager.dart';
import '../../../services/youtube_service.dart';
import '../../motion/motion.dart';
import '../../tokens/player_tokens.dart';
import '../../components/app_icon.dart';
import '../../tokens/app_icons.dart';

/// Switches the cover between artwork and video. Watches the media mode itself
/// so it can sit beside the cover rather than inside it.
class VideoModeToggle extends StatelessWidget {
  final Color accent;
  final AudioPlayerManager audioManager;

  const VideoModeToggle({
    super.key,
    required this.accent,
    required this.audioManager,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PlaybackMediaMode>(
      valueListenable: audioManager.effectiveMediaModeNotifier,
      builder: (context, mode, _) {
        final isVideo = mode == PlaybackMediaMode.video;

        return TextButton.icon(
          onPressed: () {
            MotionHaptics.selection();
            audioManager.setPreferredMediaMode(
              isVideo ? PlaybackMediaMode.audio : PlaybackMediaMode.video,
            );
          },
          icon: AppIcon(
            isVideo ? AppIcons.album : AppIcons.videoLibrary,
            size: 18,
          ),
          label: Text(
            isVideo
                ? context.l10n.playerShowArtwork
                : context.l10n.playerShowVideo,
          ),
          style: TextButton.styleFrom(
            foregroundColor: isVideo ? accent : Colors.white70,
            padding: const EdgeInsets.symmetric(
              horizontal: PlayerTokens.s4,
              vertical: PlayerTokens.s2,
            ),
          ),
        );
      },
    );
  }
}

/// Muted video synced to the audio player.
///
/// just_audio stays the single source of audio truth — the video is always
/// silent and is corrected toward the audio clock, never the other way round.
///
/// Decoding video is the most expensive thing this app ever does, so the surface
/// only runs when someone can actually see it: not while the app is backgrounded
/// (the audio keeps going through just_audio_background regardless), and not
/// while the pane has been swiped away. Correction timing lives in
/// [resolveVideoSync] rather than here.
class PlayerVideoSurface extends StatefulWidget {
  final Song song;
  final AudioPlayerManager audioManager;

  /// Whether this pane is the one on screen. Owned by the shell, which is where
  /// the pane ordering lives.
  final ValueListenable<bool> paneVisible;

  /// Lays out the video, or a status widget while the aspect ratio is null.
  final Widget Function(Widget child, double? aspectRatio) frameBuilder;

  const PlayerVideoSurface({
    super.key,
    required this.song,
    required this.audioManager,
    required this.paneVisible,
    required this.frameBuilder,
  });

  @override
  State<PlayerVideoSurface> createState() => _PlayerVideoSurfaceState();
}

class _PlayerVideoSurfaceState extends State<PlayerVideoSurface>
    with WidgetsBindingObserver {
  /// Sync is checked on a timer rather than off `positionStream`: that stream
  /// emits every 200ms, while the video's own position only refreshes from a
  /// 100ms platform poll, so comparing them any faster than this mostly measures
  /// the gap between two clocks rather than any real drift.
  static const Duration _syncInterval = Duration(seconds: 1);

  VideoPlayerController? _controller;
  Timer? _syncTimer;
  StreamSubscription<PlayerState>? _stateSub;
  bool _initialized = false;
  Object? _error;

  /// Read once after initialize, never from a listener: the controller notifies
  /// on every 100ms position poll, so rebuilding off it would rebuild the
  /// subtree ten times a second for nothing.
  double _aspectRatio = 1;

  bool _appResumed = true;
  bool _visible = true;
  bool _seeking = false;
  final Stopwatch _sinceLastSeek = Stopwatch();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appResumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _visible = widget.paneVisible.value;
    widget.paneVisible.addListener(_onPaneVisibilityChanged);
    _setUp();
  }

  @override
  void didUpdateWidget(PlayerVideoSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paneVisible != widget.paneVisible) {
      oldWidget.paneVisible.removeListener(_onPaneVisibilityChanged);
      widget.paneVisible.addListener(_onPaneVisibilityChanged);
    }
    if (oldWidget.song.filename != widget.song.filename) {
      _tearDown();
      _setUp();
    }
  }

  @override
  void dispose() {
    widget.paneVisible.removeListener(_onPaneVisibilityChanged);
    WidgetsBinding.instance.removeObserver(this);
    _tearDown();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _appResumed) return;
    _appResumed = resumed;
    // Coming back, the audio has moved on without the video, so a plain resume
    // would start from wherever it was paused. Resync before playing.
    _applyPlayState(resync: resumed);
  }

  void _onPaneVisibilityChanged() {
    final visible = widget.paneVisible.value;
    if (visible == _visible) return;
    _visible = visible;
    // Same as coming back from the background: the audio ran on while the video
    // sat paused, so it has to be put back in place before it resumes.
    _applyPlayState(resync: visible);
  }

  /// video_player has no Linux/Windows implementation: a controller there can
  /// only throw MissingPluginException.
  static final bool _supported = !Platform.isLinux && !Platform.isWindows;

  String? get _youtubeId => widget.song.isYoutube ? widget.song.remoteId : null;

  String? _resolveVideoPath() {
    // The manager writes a directly playable path into the MediaItem — on iOS
    // that may be a transcoded proxy rather than the original file.
    final tag = widget.audioManager.player.sequenceState.currentSource?.tag;
    if (tag is MediaItem) {
      final path = tag.extras?['videoPath'];
      if (path is String && path.isNotEmpty) return path;
    }
    if (widget.song.isYoutube) return null;
    final url = widget.song.url;
    return widget.song.hasVideo && url.isNotEmpty ? url : null;
  }

  Future<void> _setUp() async {
    if (!_supported) return;
    final path = _resolveVideoPath();
    final videoId = _youtubeId;
    if (path == null && videoId == null) return;

    // Without these options the video's own ExoPlayer requests audio focus the
    // moment it plays, and the system duly tells just_audio it has lost focus —
    // the music ducks or stops. Muting the video does not prevent that; only
    // declining to handle focus does.
    final options = VideoPlayerOptions(mixWithOthers: true);
    late final VideoPlayerController controller;
    if (path != null) {
      controller =
          VideoPlayerController.file(File(path), videoPlayerOptions: options);
    } else {
      // YouTube video is fetched straight into the platform player's own RAM
      // buffer and never written to disk. The audio cache already keeps the
      // track; a second copy of the pixels would dwarf it, and a music video is
      // rarely rewatched.
      final filename = widget.song.filename;
      bool stale() => !mounted || widget.song.filename != filename;
      try {
        final stream =
            await YouTubeService.instance.resolveVideoStream(videoId!);
        if (stale()) return;
        controller = VideoPlayerController.networkUrl(
          stream.url,
          videoPlayerOptions: options,
        );
      } on Object catch (error) {
        if (!stale()) setState(() => _error = error);
        return;
      }
    }
    _controller = controller;

    try {
      await controller.initialize();
      await controller.setVolume(0);
    } catch (e) {
      if (mounted && _controller == controller) setState(() => _error = e);
      return;
    }

    if (!mounted || _controller != controller) {
      await controller.dispose();
      return;
    }

    final player = widget.audioManager.player;
    await controller.seekTo(player.position);
    _sinceLastSeek
      ..reset()
      ..start();

    _stateSub = player.playerStateStream.listen((_) {
      if (_controller != controller) return;
      _applyPlayState();
    });

    await _applyPlayState();

    if (mounted) {
      setState(() {
        _aspectRatio = videoDisplayAspectRatio(
          controller.value.aspectRatio,
          controller.value.rotationCorrection,
        );
        _initialized = true;
      });
    }
  }

  /// The one place that decides whether the video is running.
  ///
  /// Three things can veto playback — the audio being paused, the app being
  /// backgrounded, the pane being swiped away — and routing all of them through
  /// here is what stops them from contradicting each other.
  Future<void> _applyPlayState({bool resync = false}) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    _syncSyncTimer();

    final player = widget.audioManager.player;
    final shouldPlay = player.playing && _appResumed && _visible;

    if (!shouldPlay) {
      if (controller.value.isPlaying) await controller.pause();
      return;
    }

    if (resync) await _seekTo(player.position);
    if (_controller != controller) return;
    if (!controller.value.isPlaying) await controller.play();
  }

  /// Runs the drift check only while there is a video on screen to drift.
  ///
  /// [_syncToAudio] already bailed out when the app was backgrounded or the
  /// pane swiped away, but a timer that fires every second to decide it has
  /// nothing to do is still a wakeup every second — for as long as a video
  /// track plays with the screen off.
  void _syncSyncTimer() {
    final wanted = _controller != null && _appResumed && _visible;
    if (wanted == (_syncTimer != null)) return;

    if (wanted) {
      _syncTimer = Timer.periodic(_syncInterval, (_) => _syncToAudio());
    } else {
      _syncTimer?.cancel();
      _syncTimer = null;
    }
  }

  Future<void> _syncToAudio() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (!_appResumed || !_visible) return;

    final player = widget.audioManager.player;
    final action = resolveVideoSync(
      audioPosition: player.position,
      videoPosition: controller.value.position,
      audioPlaying: player.playing,
      videoBuffering: controller.value.isBuffering,
      seekInFlight: _seeking,
      msSinceLastSeek: _sinceLastSeek.isRunning
          ? _sinceLastSeek.elapsedMilliseconds.toDouble()
          : double.infinity,
    );
    if (action == VideoSyncAction.none) return;

    await _seekTo(player.position);
  }

  /// Seeks with a reentrancy guard: an exact seek can take a while on a slow
  /// decoder, and stacking them up is how the old sync loop stalled playback.
  Future<void> _seekTo(Duration position) async {
    final controller = _controller;
    if (controller == null || _seeking) return;

    _seeking = true;
    try {
      await controller.seekTo(position);
    } catch (_) {
      // A seek that lands after disposal is not worth surfacing.
    } finally {
      _seeking = false;
      _sinceLastSeek
        ..reset()
        ..start();
    }
  }

  void _tearDown() {
    _syncTimer?.cancel();
    _syncTimer = null;
    _stateSub?.cancel();
    _stateSub = null;
    _controller?.dispose();
    _controller = null;
    _initialized = false;
    _error = null;
    _seeking = false;
    _sinceLastSeek.stop();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final hasSource =
        _supported && (_youtubeId != null || _resolveVideoPath() != null);

    if (_error != null || (controller == null && !hasSource)) {
      return widget.frameBuilder(const AppIcon(AppIcons.videoLibrary), null);
    }

    if (!_initialized || controller == null) {
      return widget.frameBuilder(
        const SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 2.4),
        ),
        null,
      );
    }

    // The repaint boundary keeps the beat-reactive chrome painting beside this
    // from pulling the video texture into its repaints every frame.
    return RepaintBoundary(
      child: widget.frameBuilder(VideoPlayer(controller), _aspectRatio),
    );
  }
}
