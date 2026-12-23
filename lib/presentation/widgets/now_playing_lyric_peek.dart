import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/services/lyrics_activity.dart';
import '../../domain/services/lyrics_timing_offset.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../../services/database_service.dart';
import '../models/lyrics_gap_loader_state.dart';
import '../tokens/player_tokens.dart';
import 'lyrics_gap_loader.dart';
import '../../services/ui_position_source.dart';

/// The current synced-lyric line, shown under the title on the now-playing
/// pane — the Spotify-style peek. It only appears when the track actually has
/// time-synced lyrics; unsynced or missing lyrics render nothing at all, so the
/// pane keeps its shape.
///
/// This reuses the same lyrics source and active-line logic as [LyricsPane]
/// (the repository's disk-cached `getLyrics` and the "last synced line whose
/// timestamp has passed" rule), so the peek and the full lyrics pane can never
/// disagree about which line is current.
///
/// When translated lyrics are available, the peek shows the translated text
/// (respecting the user's translation mode). Text that overflows the available
/// width scrolls horizontally (marquee) so nothing is clipped.
///
/// During long instrumental gaps it swaps to the same three-dot loader the
/// lyrics pane uses, scaled to the peek's single-line height.
class NowPlayingLyricPeek extends ConsumerStatefulWidget {
  final Song song;
  final Color accent;
  final ValueListenable<bool> paneVisible;

  /// Drawn instead when the song has no synced lyrics.
  final Widget placeholder;

  /// Replaces the accent style, where the line is a label among others.
  final TextStyle? style;

  /// Told, once a song's lyrics have been read, whether there is a line to show.
  final ValueChanged<bool>? onSynced;

  const NowPlayingLyricPeek({
    super.key,
    required this.song,
    required this.accent,
    required this.paneVisible,
    this.placeholder = const SizedBox.shrink(),
    this.style,
    this.onSynced,
  });

  @override
  ConsumerState<NowPlayingLyricPeek> createState() =>
      _NowPlayingLyricPeekState();
}

class _NowPlayingLyricPeekState extends ConsumerState<NowPlayingLyricPeek> {
  /// Same thresholds as [LyricsPane] so the peek and full lyrics agree on when
  /// a silence counts as a real gap.
  static const Duration _gapLoaderDelay = Duration(seconds: 5);
  static const Duration _minimumGapLoaderWindow = Duration(seconds: 3);
  static const Duration _gapCollapseHold = PlayerTokens.dSlow;

  List<LyricLine> _lines = const [];
  LyricTimings _timings = LyricTimings.empty;
  List<LyricLine?> _translatedLines = const [];
  bool _hasSynced = false;
  String? _loadedFilename;

  /// The line currently being sung.
  ///
  /// Resolved from a playhead subscription rather than a `StreamBuilder`: the
  /// stream ticks about five times a second and the line changes every few
  /// seconds, so building off the stream directly laid out the text — and ran
  /// the switcher's whole subtree — dozens of times per line for one visible
  /// change.
  final ValueNotifier<String> _line = ValueNotifier('');

  /// Whether the compact gap loader is occupying the peek instead of text.
  final ValueNotifier<bool> _gapVisible = ValueNotifier(false);

  /// Gap fill progress, scoped to the loader widget alone.
  final ValueNotifier<double> _gapProgress = ValueNotifier(0);

  Timer? _gapCollapseTimer;
  StreamSubscription<Duration>? _positionSub;
  bool _positionSubscriptionActive = false;

  /// The song's timing offset, in seconds.
  ///
  /// The pane shifts the playhead onto the lyric clock before it picks the
  /// active line, so without this the peek and the full lyrics view would
  /// disagree by the whole offset — and the peek is what the user watches while
  /// adjusting it. The write is debounced by the pane, so the peek settles onto
  /// the new value a couple of seconds after a tune rather than instantly.
  double _timingOffsetSeconds = 0;

  @override
  void initState() {
    super.initState();
    widget.paneVisible.addListener(_syncPositionSubscription);
    _syncPositionSubscription();
    _load();
  }

  void _syncPositionSubscription() {
    final wanted = widget.paneVisible.value;
    if (wanted == _positionSubscriptionActive) return;
    _positionSubscriptionActive = wanted;

    if (!wanted) {
      _positionSub?.cancel();
      _positionSub = null;
      return;
    }

    _positionSub = ref
        .read(audioPlayerManagerProvider)
        .player
        .uiPositionStream
        .listen(_onPosition);
    _onPosition(ref.read(audioPlayerManagerProvider).player.position);
  }

  @override
  void dispose() {
    _gapCollapseTimer?.cancel();
    widget.paneVisible.removeListener(_syncPositionSubscription);
    _positionSub?.cancel();
    _line.dispose();
    _gapVisible.dispose();
    _gapProgress.dispose();
    super.dispose();
  }

  void _onPosition(Duration position) {
    if (!_hasSynced) return;

    final adjustedPosition = applyLyricsTimingOffset(
      position,
      _timingOffsetSeconds,
    );

    final gap = computeLyricsGapLoaderState(
      timings: _timings,
      position: adjustedPosition,
      delay: _gapLoaderDelay,
      minimumWindow: _minimumGapLoaderWindow,
    );

    if (gap.shouldShow) {
      _gapCollapseTimer?.cancel();
      _gapCollapseTimer = null;
      _gapVisible.value = true;
      _gapProgress.value = gap.progress;
      // Clear the lyric so the switcher does not flash old text under the dots.
      if (_line.value.isNotEmpty) _line.value = '';
      return;
    }

    if (_gapVisible.value && _gapCollapseTimer == null) {
      _gapProgress.value = 1;
      _gapCollapseTimer = Timer(_gapCollapseHold, () {
        if (!mounted) return;
        _gapVisible.value = false;
        _gapProgress.value = 0;
        _gapCollapseTimer = null;
        _onPosition(ref.read(audioPlayerManagerProvider).player.position);
      });
      return;
    }

    if (_gapVisible.value) return;

    final active = _activeIndexFor(adjustedPosition);
    final resolved = active >= 0 ? _resolveText(active) : '';
    if (resolved != _line.value) {
      _line.value = resolved;
    }
  }

  @override
  void didUpdateWidget(NowPlayingLyricPeek oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paneVisible != widget.paneVisible) {
      oldWidget.paneVisible.removeListener(_syncPositionSubscription);
      widget.paneVisible.addListener(_syncPositionSubscription);
      _syncPositionSubscription();
    }
    if (oldWidget.song.filename != widget.song.filename) _load();
  }

  /// Resolves what text to display for the active lyric line, considering
  /// translated lyrics and the user's translation mode.
  String _resolveText(int activeIndex, {String? modeOverride}) {
    if (activeIndex < 0 || activeIndex >= _lines.length) return '';

    final mode =
        modeOverride ?? ref.read(settingsProvider).lyricsTranslationMode;
    final translated =
        _translatedLines.isNotEmpty && activeIndex < _translatedLines.length
            ? _translatedLines[activeIndex]
            : null;
    if (translated == null || translated.text.trim().isEmpty) {
      return _lines[activeIndex].text.trim();
    }
    // Avoid showing a "translation" that is identical to the original — this
    // happens for mixed-language tracks where only foreign lines are translated
    // and the rest are echoed back. Duplicating it in the peek would flicker.
    if (translated.text.trim() == _lines[activeIndex].text.trim()) {
      return _lines[activeIndex].text.trim();
    }

    // Both 'replace' and 'subtext' modes show the translated text in the peek
    // (the full pane shows subtext alongside the original; the peek is
    // constrained to one line so it shows the translation directly).
    if (mode == 'replace' || mode == 'subtext') {
      return translated.text.trim();
    }

    return _lines[activeIndex].text.trim();
  }

  void _refreshActiveLine() {
    if (!_hasSynced || _gapVisible.value) return;
    final active = _activeIndexFor(
      ref.read(audioPlayerManagerProvider).player.position,
    );
    final resolved = active >= 0 ? _resolveText(active) : '';
    if (resolved != _line.value) _line.value = resolved;
  }

  Future<void> _load() async {
    final filename = widget.song.filename;
    _gapCollapseTimer?.cancel();
    _gapCollapseTimer = null;
    _loadedFilename = filename;
    _hasSynced = false;
    _lines = const [];
    _timings = LyricTimings.empty;
    _translatedLines = const [];
    _gapVisible.value = false;
    _gapProgress.value = 0;

    final offset = await DatabaseService.instance.getLyricsTimingOffset(
      filename,
    );
    if (!mounted || _loadedFilename != filename) return;
    _timingOffsetSeconds = offset;

    final content = await ref.read(songRepositoryProvider).getLyrics(
          widget.song,
        );
    if (!mounted || _loadedFilename != filename) return;

    final rawParsed = (content == null || content.trim().isEmpty)
        ? const <LyricLine>[]
        : LyricLine.parse(content);
    final parsed = filterMusicalSymbolLines(rawParsed);

    setState(() {
      _lines = parsed;
      _timings = buildLyricTimings(parsed, const []);
      _hasSynced = parsed.any((l) => l.isSynced);
    });
    widget.onSynced?.call(_hasSynced);

    // Load translated lyrics if available
    if (parsed.isNotEmpty) {
      final settings = ref.read(settingsProvider);
      final translatedContent =
          await DatabaseService.instance.getTranslatedLyrics(
        filename,
        settings.lyricsTargetLanguage,
        sourceContent: content,
      );

      if (!mounted || _loadedFilename != filename) return;

      if (translatedContent != null &&
          translatedContent != '[SAME_LANG]' &&
          translatedContent.trim().isNotEmpty) {
        // Stale cache that duplicates the source can be left over from the
        // timestamp-stripping bug. Pane owns the deletion, but handle it here
        // too so a direct peek load does not briefly show mis-aligned plain
        // lines when no pane is alive.
        if (translatedContent.trim() == content?.trim()) {
          await DatabaseService.instance
              .deleteTranslatedLyrics(filename, settings.lyricsTargetLanguage);
        } else {
          final translatedParsed = LyricLine.alignTranslation(
            parsed,
            LyricLine.parse(translatedContent),
          );
          if (mounted) {
            setState(() {
              _translatedLines = translatedParsed;
            });
          }
        }
      }
    }

    if (!mounted) return;
    _line.value = '';
    _onPosition(ref.read(audioPlayerManagerProvider).player.position);
  }

  int _activeIndexFor(Duration position) {
    int idx = -1;
    for (int i = 0; i < _lines.length; i++) {
      if (!_lines[i].isSynced) continue;
      if (_lines[i].time <= position) {
        idx = i;
      } else {
        break;
      }
    }
    return idx;
  }

  /// The dots and the marquee loop for as long as they are mounted, so they
  /// stand still while paused or behind another pane.
  Widget _whileWatched(Widget child) {
    final playing = ref.read(audioPlayerManagerProvider).playingNotifier;
    return ListenableBuilder(
      listenable: Listenable.merge([playing, widget.paneVisible]),
      child: child,
      builder: (context, child) => TickerMode(
        enabled: playing.value && widget.paneVisible.value,
        child: child!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Lyrics live in the audio file, not in provider state. Same signal the
    // lyrics pane uses so a freshly fetched track shows up without reopening.
    ref.listen(lyricsRevisionProvider, (_, __) => _load());
    ref.listen(translationRevisionProvider, (_, __) => _load());
    ref.listen(
      settingsProvider.select((s) => s.lyricsTargetLanguage),
      (_, __) => _load(),
    );
    ref.listen(
      settingsProvider.select((s) => s.lyricsTranslationMode),
      (_, __) => _refreshActiveLine(),
    );

    if (!_hasSynced) return widget.placeholder;

    return SizedBox(
      height: 24,
      child: ListenableBuilder(
        listenable: Listenable.merge([_line, _gapVisible]),
        builder: (context, _) {
          final showingGap = _gapVisible.value;
          final text = _line.value;

          return AnimatedSwitcher(
            duration: PlayerTokens.dBase,
            switchInCurve: PlayerTokens.cStandard,
            switchOutCurve: PlayerTokens.cStandard,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.35),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: showingGap
                ? ValueListenableBuilder<double>(
                    key: const ValueKey('lyric-peek-gap'),
                    valueListenable: _gapProgress,
                    builder: (context, progress, _) => _whileWatched(
                      LyricsGapLoader(
                        progress: progress,
                        accent: widget.accent,
                        compact: true,
                      ),
                    ),
                  )
                : text.isEmpty
                    ? const SizedBox.shrink(key: ValueKey('lyric-peek-empty'))
                    : KeyedSubtree(
                        key: ValueKey(text),
                        child: _whileWatched(
                          _MarqueeText(
                            text: text,
                            style: widget.style ??
                                PlayerTokens.trackSubtitle(context).copyWith(
                                  color: widget.accent,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16.5,
                                ),
                          ),
                        ),
                      ),
          );
        },
      ),
    );
  }
}

/// A text widget that horizontally auto-scrolls (marquee) when the text
/// overflows its available width. It slowly scrolls to the end, pauses, then
/// scrolls back to the start — making long lines fully readable in the
/// constrained peek area.
class _MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle style;

  const _MarqueeText({
    required this.text,
    required this.style,
  });

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText>
    with SingleTickerProviderStateMixin {
  static const Duration _scrollForward = Duration(milliseconds: 3000);
  static const Duration _scrollBack = Duration(milliseconds: 2500);
  static const Duration _holdEnd = Duration(milliseconds: 2000);
  static const Duration _holdStart = Duration(milliseconds: 1500);

  final ScrollController _controller = ScrollController();
  late final AnimationController _anim;

  /// The holds are timers: an animation that is only waiting still redraws the
  /// window every frame.
  Timer? _hold;
  bool _overflows = false;
  double _scrollExtent = 0;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: _scrollForward,
      reverseDuration: _scrollBack,
    )
      ..addListener(_tick)
      ..addStatusListener(_onStatus);
    _measure();
  }

  @override
  void didUpdateWidget(_MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text) return;
    _hold?.cancel();
    _anim.reset();
    _overflows = false;
    _measure();
  }

  @override
  void dispose() {
    _hold?.cancel();
    _anim.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (!_overflows) return;
    if (status == AnimationStatus.completed) {
      _hold = Timer(_holdEnd, _anim.reverse);
    } else if (status == AnimationStatus.dismissed) {
      _hold = Timer(_holdStart, _anim.forward);
    }
  }

  void _measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final extent = _controller.position.maxScrollExtent;
      if (extent <= 0.5) return;
      setState(() {
        _overflows = true;
        _scrollExtent = extent;
      });
      _anim.forward(from: 0);
    });
  }

  void _tick() {
    if (!_overflows || !_controller.hasClients) return;
    final target = _anim.value * _scrollExtent;
    if ((target - _controller.position.pixels).abs() > 0.3) {
      _controller.jumpTo(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          physics: _overflows
              ? const NeverScrollableScrollPhysics()
              : const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: constraints.maxWidth,
            ),
            child: Text(
              widget.text,
              maxLines: 1,
              style: widget.style,
            ),
          ),
        );
      },
    );
  }
}
