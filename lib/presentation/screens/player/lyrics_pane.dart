import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/rich_lyrics.dart';
import '../../../l10n/l10n.dart';
import '../../../domain/services/lyrics_activity.dart';
import '../../../domain/services/lyrics_session.dart';
import '../../../domain/services/lyrics_timing_offset.dart';
import '../../../models/song.dart';
import '../../../providers/providers.dart';
import '../../../providers/search_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/database_service.dart';
import '../../../services/display_refresh_service.dart';
import '../../../services/lingva_translate_service.dart';
import '../../../services/lrclib_service.dart';
import '../../components/app_feedback.dart';
import '../../components/progressive_edge_fade.dart';
import '../../dialogs/lyrics_search_sheet.dart';
import '../../dialogs/lyrics_translation_sheet.dart';
import '../../models/lyrics_gap_loader_state.dart';
import '../../motion/motion.dart';
import '../../tokens/player_tokens.dart';
import '../../utils/wide_layout.dart';
import '../../widgets/lyrics_gap_loader.dart';
import '../../widgets/lyrics_line.dart';
import '../../widgets/lyrics_resume_button.dart';
import 'lyrics_timing_control.dart';
import 'lyrics_timing_sheet.dart';
import '../../../services/ui_position_source.dart';
import '../../motion/paced_ticker.dart';

/// Left pane. Content only — the shell owns the backdrop, header, pill and
/// transport dock. Do not add a Scaffold, AppBar or background here.
class LyricsPane extends ConsumerStatefulWidget {
  final Song song;
  final Color accent;
  final ValueListenable<bool> paneVisible;

  /// Sidebar mode: smaller lines and no action strip.
  final bool compact;

  const LyricsPane({
    super.key,
    required this.song,
    required this.accent,
    required this.paneVisible,
    this.compact = false,
  });

  @override
  ConsumerState<LyricsPane> createState() => _LyricsPaneState();

  /// Where to put the lyrics viewport on [attempt] while line [index] is still
  /// being waited on.
  ///
  /// A lazy list does not lay a line out until it is near the viewport, so a
  /// far-off active line has no measured offset. The base term places the line
  /// near the anchor on the assumption that every line is [estimatedLineHeight]
  /// tall; the retry term steps the viewport *towards* the line, so a fallen-short
  /// or overshot estimate still reaches it. Clamped to the scroll range.
  @visibleForTesting
  static double scrollAttemptOffset({
    required int index,
    required int attempt,
    required double actionStripHeight,
    required double estimatedLineHeight,
    required double activeLineAnchor,
    required double retryViewportStep,
    required double viewport,
    required double minExtent,
    required double maxExtent,
    required double currentOffset,
  }) {
    final estimate = actionStripHeight +
        index * estimatedLineHeight -
        viewport * activeLineAnchor;
    // Step up when the estimate landed past the line, down when it fell short.
    final double direction = estimate < currentOffset ? -1.0 : 1.0;
    return (estimate + direction * viewport * retryViewportStep * attempt)
        .clamp(minExtent, maxExtent);
  }

  /// A simulated line renders karaoke only when the toggle is on; a true
  /// network line always renders. Centralises the distinction so the setting
  /// can never hide genuine word-sync.
  @visibleForTesting
  static RichLyricLine? effectiveWordLine(
    RichLyricLine? line,
    bool simulateEnabled,
  ) {
    if (line == null || line.words.isEmpty) return null;
    if (!line.isSimulated) return line;
    return simulateEnabled ? line : null;
  }

  /// True word-sync is present when any line carries real (non-simulated)
  /// word timings.
  @visibleForTesting
  static bool hasTrueWordSync(Iterable<RichLyricLine?> lines) {
    return lines.any(
      (line) => line != null && line.words.isNotEmpty && !line.isSimulated,
    );
  }

  @visibleForTesting
  static String normalizeLyricText(String value) {
    final lower = value.replaceAll('’', "'").replaceAll('‘', "'").toLowerCase();
    final cleaned = lower.replaceAll(
      RegExp(r'[^\p{L}\p{N}\s]', unicode: true),
      '',
    );
    return cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Normalised equality or containment. Short fragments (< 3 chars) must
  /// match exactly so single characters cannot align unrelated lines.
  @visibleForTesting
  static bool lyricTextsMatch(String a, String b) {
    final normA = normalizeLyricText(a);
    final normB = normalizeLyricText(b);
    if (normA.isEmpty || normB.isEmpty) return normA == normB;
    if (normA == normB) return true;
    if (normA.contains(normB) || normB.contains(normA)) return true;

    // Check core text without parenthetical ad-libs
    final coreA = normalizeLyricText(a.replaceAll(RegExp(r'\([^)]*\)'), ' '));
    final coreB = normalizeLyricText(b.replaceAll(RegExp(r'\([^)]*\)'), ' '));
    if (coreA.isNotEmpty && coreB.isNotEmpty) {
      if (coreA == coreB) return true;
      if (coreA.length >= 3 && coreB.length >= 3) {
        if (coreA.contains(coreB) || coreB.contains(coreA)) return true;
      }
    }

    if (normA.length < 3 || normB.length < 3) return false;
    return false;
  }

  static String _cleanWord(String text) {
    final clean = text
        .replaceAll('’', '')
        .replaceAll('‘', '')
        .replaceAll("'", '')
        .toLowerCase();
    return clean.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  }

  static List<String> _wordsOf(String text) {
    final clean = text
        .replaceAll('’', '')
        .replaceAll('‘', '')
        .replaceAll("'", '')
        .toLowerCase();
    final withSpaces =
        clean.replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ');
    return withSpaces.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  }

  /// Aligns network rich lines to local rows. Supports 1-to-many line splitting,
  /// many-to-1 combining, and word-level slicing so split lines receive their
  /// exact word timings rather than being locked or marked null.
  @visibleForTesting
  static List<RichLyricLine?> alignRichLyrics(
    List<LyricLine> local,
    RichLyrics rich,
  ) {
    final richLines = rich.lines
        .where(
          (line) =>
              line.text.trim().isNotEmpty && !containsMusicalSymbol(line.text),
        )
        .toList();

    if (richLines.isEmpty) {
      return List<RichLyricLine?>.filled(local.length, null);
    }

    final cursors = richLines.map((l) => _RichCursor(l)).toList();
    final aligned = <RichLyricLine?>[];
    var rIdx = 0;

    for (var localIdx = 0; localIdx < local.length; localIdx++) {
      final localLine = local[localIdx];
      if (!localLine.isSynced) {
        aligned.add(null);
        continue;
      }

      final targetWords = _wordsOf(localLine.text);
      if (targetWords.isEmpty) {
        aligned.add(null);
        continue;
      }

      List<RichLyricWord>? matchedWords;
      RichLyricLine? exactLine;
      var found = false;

      final searchLimit =
          (rIdx + 4 < cursors.length) ? rIdx + 4 : cursors.length;
      final searchStart =
          (rIdx > 0 && cursors[rIdx - 1].remainingWords.isNotEmpty)
              ? rIdx - 1
              : rIdx;

      for (var searchR = searchStart; searchR < searchLimit; searchR++) {
        final rc = cursors[searchR];
        final remWords = rc.remainingWords;
        if (remWords.isEmpty) continue;

        final remNorms = remWords.map((w) => _cleanWord(w.text)).toList();

        var overlap = 0;
        var targetPtr = 0;
        var remPtr = 0;
        while (targetPtr < targetWords.length && remPtr < remNorms.length) {
          final tw = targetWords[targetPtr];
          final rw = remNorms[remPtr];
          if (tw == rw ||
              (tw.length >= 3 && (tw.contains(rw) || rw.contains(tw)))) {
            overlap++;
            targetPtr++;
            remPtr++;
          } else {
            // Look ahead 1 word in either stream to skip minor transcription variants
            if (remPtr + 1 < remNorms.length &&
                (targetWords[targetPtr] == remNorms[remPtr + 1] ||
                    (targetWords[targetPtr].length >= 3 &&
                        (targetWords[targetPtr]
                                .contains(remNorms[remPtr + 1]) ||
                            remNorms[remPtr + 1]
                                .contains(targetWords[targetPtr]))))) {
              remPtr++;
            } else if (targetPtr + 1 < targetWords.length &&
                (targetWords[targetPtr + 1] == remNorms[remPtr] ||
                    (targetWords[targetPtr + 1].length >= 3 &&
                        (targetWords[targetPtr + 1]
                                .contains(remNorms[remPtr]) ||
                            remNorms[remPtr]
                                .contains(targetWords[targetPtr + 1]))))) {
              targetPtr++;
            } else {
              targetPtr++;
              remPtr++;
            }
          }
        }

        final isSignificant = overlap >= 2 ||
            overlap == targetWords.length ||
            (targetWords.isNotEmpty && overlap / targetWords.length >= 0.4);

        if (overlap > 0 && isSignificant) {
          final assigned = remWords.sublist(0, remPtr);
          rc.cursor += remPtr;
          matchedWords = List.of(assigned);

          // Check if remaining target words continue into next rich line
          final remTarget = targetWords.sublist(
            targetPtr < targetWords.length ? targetPtr : targetWords.length,
          );
          if (remTarget.isNotEmpty && searchR + 1 < cursors.length) {
            final nextRc = cursors[searchR + 1];
            final nextRem = nextRc.remainingWords;
            final nextNorms = nextRem.map((w) => _cleanWord(w.text)).toList();
            var nextMatch = 0;
            while (
                nextMatch < remTarget.length && nextMatch < nextNorms.length) {
              final tw = remTarget[nextMatch];
              final nn = nextNorms[nextMatch];
              if (tw == nn ||
                  (tw.length >= 3 && (tw.contains(nn) || nn.contains(tw)))) {
                nextMatch++;
              } else {
                break;
              }
            }
            if (nextMatch > 0) {
              matchedWords.addAll(nextRem.sublist(0, nextMatch));
              nextRc.cursor += nextMatch;
            }
          }

          if (remPtr == rc.line.words.length &&
              matchedWords.length == rc.line.words.length &&
              lyricTextsMatch(rc.line.text, localLine.text)) {
            exactLine = rc.line;
          } else if (rc.remainingWords.isNotEmpty) {
            // If the next local line doesn't match the remaining words,
            // this line was a 1-to-1 match with transcription differences.
            var nextLineMatchesRemaining = false;
            if (localIdx + 1 < local.length) {
              final nextLocalWords = _wordsOf(local[localIdx + 1].text);
              if (nextLocalWords.isNotEmpty) {
                final remRemainingNorms =
                    rc.remainingWords.map((w) => _cleanWord(w.text)).toList();
                var checkMatch = 0;
                while (checkMatch < nextLocalWords.length &&
                    checkMatch < remRemainingNorms.length) {
                  final tw = nextLocalWords[checkMatch];
                  final rw = remRemainingNorms[checkMatch];
                  if (tw == rw ||
                      (tw.length >= 3 &&
                          (tw.contains(rw) || rw.contains(tw)))) {
                    checkMatch++;
                  } else {
                    break;
                  }
                }
                if (checkMatch > 0) {
                  nextLineMatchesRemaining = true;
                }
              }
            }

            if (!nextLineMatchesRemaining) {
              matchedWords.addAll(rc.remainingWords);
              rc.cursor = rc.line.words.length;
            }
          }

          rIdx = searchR;
          if (rc.remainingWords.isEmpty) {
            rIdx = searchR + 1;
          }
          found = true;
          break;
        }
      }

      if (!found) {
        final fbLimit = (rIdx + 5 < cursors.length) ? rIdx + 5 : cursors.length;
        final fbStart = (rIdx >= 2) ? rIdx - 2 : 0;
        for (var searchR = fbStart; searchR < fbLimit; searchR++) {
          final rc = cursors[searchR];
          if (rc.cursor > 0) continue;
          final delta = (rc.line.start - localLine.time).abs();
          final textMatch = lyricTextsMatch(rc.line.text, localLine.text);

          if (textMatch && delta <= const Duration(seconds: 4)) {
            exactLine = rc.line;
            matchedWords = rc.line.words;
            rc.cursor = rc.line.words.length;
            rIdx = searchR + 1;
            found = true;
            break;
          }
        }
      }

      if (exactLine != null) {
        aligned.add(exactLine);
      } else if (matchedWords != null && matchedWords.isNotEmpty) {
        aligned.add(RichLyricLine(
          start: matchedWords.first.start,
          end: matchedWords.last.end,
          text: localLine.text,
          words: matchedWords,
          isSimulated: false,
        ));
      } else {
        aligned.add(null);
      }
    }

    return aligned;
  }

  /// True lines win wherever present; simulated lines only fill gaps when the
  /// toggle is on. Wordless true rows fall through to the simulated fallback.
  @visibleForTesting
  static List<RichLyricLine?> mergeWordLines({
    required List<LyricLine> local,
    required List<RichLyricLine?> trueAligned,
    required List<RichLyricLine?> simulatedFallback,
    required bool simulateEnabled,
  }) {
    final merged = <RichLyricLine?>[];
    for (var i = 0; i < local.length; i++) {
      final trueLine = i < trueAligned.length ? trueAligned[i] : null;
      if (trueLine != null && trueLine.words.isNotEmpty) {
        merged.add(trueLine);
        continue;
      }
      if (simulateEnabled) {
        final simulated =
            i < simulatedFallback.length ? simulatedFallback[i] : null;
        merged.add(
          simulated != null && simulated.words.isNotEmpty ? simulated : null,
        );
      } else {
        merged.add(null);
      }
    }
    return merged;
  }
}

class _LyricsPaneState extends ConsumerState<LyricsPane>
    with
        AutomaticKeepAliveClientMixin,
        TickerProviderStateMixin,
        WidgetsBindingObserver {
  /// How far down the viewport the active line sits while auto-scrolling.
  static const double _activeLineAnchor = PlayerTokens.lyricsScrollPosRatio;

  /// Auto-scroll stays out of the way for this long after a manual scroll.
  static const Duration _manualScrollGrace = Duration(milliseconds: 2500);

  /// The gap loader only earns its place once the silence is long enough to
  /// read as a real instrumental break.
  static const Duration _gapLoaderDelay = Duration(seconds: 5);

  /// Below this the loader would barely finish appearing, so it stays away.
  static const Duration _minimumGapLoaderWindow = Duration(seconds: 3);

  /// Vertical space the find-lyrics button occupies at the top of the pane —
  /// its 48pt touch target plus the inset above it. The lyrics list pads by
  /// this much so a line never scrolls under the button.
  static const double _actionStripHeight = 48 + PlayerTokens.s1;

  /// Height assumed for a line that has not been laid out yet. Plain lines are
  /// ~68px; translated subtext or wrapped lines are taller, so alignment must
  /// not trust this estimate — see [_alignToLine].
  static const double _estimatedLineHeight = 72;

  /// The sidebar pane's type and padding are under half the full pane's, so the
  /// full-size number overshot every line.
  static const double _compactEstimatedLineHeight = 40;

  /// How far each retry steps towards a line the estimate has not reached.
  static const double _alignRetryViewportStep = 0.5;

  /// The pane follows the singing itself, so a scrollbar is just noise.
  static final ScrollBehavior _noScrollbars =
      const MaterialScrollBehavior().copyWith(scrollbars: false);

  /// Upper bound on not-yet-built retries, so a line that keeps eluding the
  /// estimate can never keep the pane in an endless post-frame loop. The list
  /// then sits close enough that the next line change re-aligns it.
  static const int _maxAlignAttempts = 5;

  final ScrollController _scrollController = ScrollController();

  /// Apple-style line handoff: the viewport jumps to the new anchor at once and
  /// each row eases from its old position, rows after the active line starting
  /// a beat later so the list unspools downward instead of sliding as a block.
  static const Duration _cascadeStagger = PlayerTokens.dLyricsCascadeStagger;
  static final Duration _cascadeTotal = PlayerTokens.dLyricsCascade +
      _cascadeStagger * PlayerTokens.lyricsCascadeMaxSteps;
  late final AnimationController _cascade =
      AnimationController(vsync: this, duration: _cascadeTotal, value: 1);
  double _cascadeDelta = 0;
  int _cascadeFrom = 0;

  /// The player reports its position about five times a second, which makes a
  /// word wipe advance in visible steps. Between samples a ticker extrapolates
  /// from the last one so the wipe moves every frame.
  ///
  /// 60 updates a second is all a wipe can show, so a faster display is not
  /// driven at its full rate for it.
  late final PacedTicker _frameTicker;
  Duration _sampleAt = Duration.zero;
  Duration _sampleElapsed = Duration.zero;

  final Map<int, GlobalKey> _lineKeys = {};
  final LyricsSession _lyricsSession = LyricsSession();
  final LrclibService _lrclibService = LrclibService();

  List<LyricLine>? _lyrics;
  List<RichLyricLine?> _wordLines = const [];
  String? _rawLyricsContent;
  List<LyricLine?>? _translatedLyrics;
  bool _translating = false;
  bool _hasCachedTranslation = false;
  bool _isSameLanguage = false;
  bool _loading = true;
  bool _hasSynced = false;
  String? _loadedFilename;
  int _loadGeneration = 0;

  /// The playhead is followed off a subscription rather than a `StreamBuilder`
  /// around the list.
  ///
  /// `uiPositionStream` emits about five times a second for as long as anything is
  /// playing, and wrapping the `ListView` in it rebuilt every lyric in the song —
  /// on every screen this pane is alive behind, whether or not anything visible
  /// had changed. What the list actually depends on is the *active line*, which
  /// changes every few seconds. Splitting the two means the ticks land on three
  /// small notifiers and the list rebuilds when the singing moves on.
  final ValueNotifier<LyricsActivity> _activity =
      ValueNotifier(LyricsActivity.idle);
  LyricTimings _timings = LyricTimings.empty;
  final ValueNotifier<Duration> _playbackPosition =
      ValueNotifier(Duration.zero);

  /// Index the gap loader is inserted before, or -1 when it is hidden. Changes
  /// once per instrumental break.
  final ValueNotifier<int> _gapSlot = ValueNotifier(-1);

  /// The loader's fill. This is the one thing here that genuinely wants every
  /// tick, so it is scoped to the loader widget alone.
  final ValueNotifier<double> _gapProgress = ValueNotifier(0);

  /// True when manual scroll paused autoscroll, revealing the resume pill.
  final ValueNotifier<bool> _autoscrollPaused = ValueNotifier(false);

  /// After the gap ends we keep the slot for one collapse animation so the
  /// reserved space can AnimatedSize shut instead of vanishing in a frame.
  Timer? _gapCollapseTimer;
  static const Duration _gapCollapseHold = PlayerTokens.dLyricsLoaderTransition;

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<bool>? _playingSub;
  bool _appResumed = true;
  Timer? _lyricsTimingSaveTimer;
  bool _timingControlVisible = false;

  /// Owns the offset, its active rung and the anchored slider window. Not a
  /// plain field because the pill and the sheet edit the same value from two
  /// places at once, and because rebuilding the whole action strip on every
  /// 10ms nudge would drag the rest of the pane's layout along with it.
  late final LyricsTimingController _timing = LyricsTimingController()
    ..onChanged = _onLyricsTimingChanged;
  DateTime? _lastManualScroll;
  bool _positionSubscriptionActive = false;

  /// Set while we drive the scroll ourselves, so our own motion is not
  /// mistaken for the user taking over.
  bool _autoScrolling = false;

  /// Bumped on every auto-scroll request so a newer active line cancels any
  /// still-pending alignment from an older one instead of two chains fighting
  /// over the scroll position.
  int _scrollRequestId = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _frameTicker = PacedTicker(
      vsync: this,
      onTick: _onFrame,
      interval: const Duration(microseconds: 16667),
    );
    _scrollController.addListener(_onUserScroll);
    WidgetsBinding.instance.addObserver(this);
    _appResumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    widget.paneVisible.addListener(_syncPositionSubscription);
    _syncPositionSubscription();
    _load();
  }

  @override
  void didUpdateWidget(LyricsPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paneVisible != widget.paneVisible) {
      oldWidget.paneVisible.removeListener(_syncPositionSubscription);
      widget.paneVisible.addListener(_syncPositionSubscription);
      _syncPositionSubscription();
    }
    if (oldWidget.song.filename != widget.song.filename) _load();
  }

  void _syncPositionSubscription() {
    final wanted = widget.paneVisible.value;
    if (wanted == _positionSubscriptionActive) return;
    _positionSubscriptionActive = wanted;

    if (!wanted) {
      _positionSub?.cancel();
      _positionSub = null;
      _playingSub?.cancel();
      _playingSub = null;
      _syncFrameTicker();
      return;
    }

    final player = ref.read(audioPlayerManagerProvider).player;
    _positionSub = player.uiPositionStream.listen(_onSample);
    _playingSub = player.playingStream.listen((_) => _syncFrameTicker());
    _onSample(player.position);
  }

  /// A running [Ticker] schedules a frame every vsync, and each frame
  /// re-composites and re-rasterizes the whole window, so it only runs while
  /// something needs sub-sample motion: playing, foregrounded, and either a
  /// word wipe or the gap loader on screen. Line-synced lyrics ride the ~5Hz
  /// position samples and keep the app idle between them.
  void _syncFrameTicker() {
    final player = ref.read(audioPlayerManagerProvider).player;
    final needed = _positionSubscriptionActive &&
        _appResumed &&
        player.playing &&
        (_gapSlot.value >= 0 || _activeHasWords());
    if (needed && !_frameTicker.isActive) {
      // A restarted ticker counts from zero, so rebase the sample to it.
      _lastFrameElapsed = Duration.zero;
      _sampleElapsed = Duration.zero;
      _sampleAt = player.position;
      _frameTicker.start();
    } else if (!needed && _frameTicker.isActive) {
      _frameTicker.stop();
      _lastFrameElapsed = Duration.zero;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _appResumed) return;
    _appResumed = resumed;
    _syncFrameTicker();
  }

  void _onSample(Duration position) {
    _sampleAt = position;
    _sampleElapsed = _lastFrameElapsed;
    _onPosition(position);
    _syncFrameTicker();
  }

  Duration _lastFrameElapsed = Duration.zero;

  bool _activeHasWords() {
    final simulate = ref.read(settingsProvider).lyricsSimulatedRichSyncEnabled;
    for (final index in _activity.value.active) {
      if (index < 0 || index >= _wordLines.length) continue;
      if (LyricsPane.effectiveWordLine(_wordLines[index], simulate) != null) {
        return true;
      }
    }
    return false;
  }

  void _rebuildTimings() {
    _timings = buildLyricTimings(_lyrics ?? const <LyricLine>[], _wordLines);
  }

  Duration _lineStart(int index, bool simulateEnabled) {
    if (index < _timings.length) {
      return _timings.startFor(index, simulateEnabled);
    }
    final lyrics = _lyrics;
    return lyrics != null && index < lyrics.length
        ? lyrics[index].time
        : Duration.zero;
  }

  void _onFrame(Duration elapsed) {
    _lastFrameElapsed = elapsed;
    final player = ref.read(audioPlayerManagerProvider).player;
    if (!player.playing) return;
    // Per-frame extrapolation only matters for word wipes and the gap dots;
    // plain line-synced lyrics are fine on the ~5Hz position samples.
    if (_gapSlot.value < 0 && !_activeHasWords()) return;
    final Duration dt = elapsed - _sampleElapsed;
    // A muted ticker's elapsed includes the pause; re-anchor rather than jump.
    if (dt > const Duration(milliseconds: 250)) {
      _sampleElapsed = elapsed;
      _sampleAt = player.position;
      return;
    }
    final extrapolated = _sampleAt +
        Duration(microseconds: (dt.inMicroseconds * player.speed).round());
    _onPosition(extrapolated);
  }

  @override
  void dispose() {
    _gapCollapseTimer?.cancel();
    _lyricsTimingSaveTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.paneVisible.removeListener(_syncPositionSubscription);
    _positionSub?.cancel();
    _playingSub?.cancel();
    _scrollController.removeListener(_onUserScroll);
    _scrollController.dispose();
    _cascade.dispose();
    _frameTicker.dispose();
    _timing.dispose();
    _activity.dispose();
    _playbackPosition.dispose();
    _gapSlot.dispose();
    _gapProgress.dispose();
    _autoscrollPaused.dispose();
    super.dispose();
  }

  /// Turns a playhead tick into the three things the pane actually renders from.
  /// Runs off the widget tree entirely: nothing here rebuilds unless one of the
  /// values changed.
  void _onPosition(Duration position) {
    final adjustedPosition = applyLyricsTimingOffset(position, _timing.seconds);
    _playbackPosition.value = adjustedPosition;
    final lyrics = _lyrics;
    if (lyrics == null || lyrics.isEmpty || !_hasSynced) return;
    if (_timings.length != lyrics.length) _rebuildTimings();

    final simulateEnabled =
        ref.read(settingsProvider).lyricsSimulatedRichSyncEnabled;
    final activity = lyricsActivityAt(
      _timings,
      adjustedPosition,
      simulateEnabled: simulateEnabled,
    );
    if (activity != _activity.value) {
      final anchorMoved = activity.anchor != _activity.value.anchor;
      _activity.value = activity;
      if (anchorMoved && activity.anchor >= 0) {
        _maybeAutoScroll(activity.anchor);
      }
    }

    final gap = computeLyricsGapLoaderState(
      timings: _timings,
      position: adjustedPosition,
      delay: _gapLoaderDelay,
      minimumWindow: _minimumGapLoaderWindow,
      simulateEnabled: simulateEnabled,
    );

    if (gap.shouldShow) {
      _gapCollapseTimer?.cancel();
      _gapCollapseTimer = null;
      _gapSlot.value = gap.insertBeforeLyricIndex;
      _gapProgress.value = gap.progress;
    } else if (_gapSlot.value >= 0 && _gapCollapseTimer == null) {
      // Drive the loader's own exit to completion, then clear the slot so
      // AnimatedSize can collapse the row height.
      _gapProgress.value = 1;
      _gapCollapseTimer = Timer(_gapCollapseHold, () {
        if (!mounted) return;
        _gapSlot.value = -1;
        _gapProgress.value = 0;
        _gapCollapseTimer = null;
      });
    }
  }

  void _onUserScroll() {
    // Only a user drag should suppress auto-scroll; our own motion must not.
    if (_autoScrolling || !_scrollController.hasClients) return;
    if (_scrollController.position.userScrollDirection !=
        ScrollDirection.idle) {
      DisplayRefreshService.instance.boost120();
      _lastManualScroll = DateTime.now();
      if (!_autoscrollPaused.value) {
        _autoscrollPaused.value = true;
      }
    }
  }

  void _resumeAutoscroll() {
    _lastManualScroll = null;
    _autoscrollPaused.value = false;
    final anchor = _activity.value.anchor;
    if (anchor >= 0) {
      _maybeAutoScroll(anchor);
    }
  }

  Future<void> _load() async {
    final song = widget.song;
    final filename = song.filename;
    final generation = ++_loadGeneration;
    bool isCurrent() => mounted && generation == _loadGeneration;
    _gapCollapseTimer?.cancel();
    _gapCollapseTimer = null;
    setState(() {
      _loading = true;
      _lyrics = null;
      _wordLines = const [];
      _timings = LyricTimings.empty;
      _hasSynced = false;
      _loadedFilename = filename;
      _lineKeys.clear();
    });
    _activity.value = LyricsActivity.idle;
    _gapSlot.value = -1;
    _gapProgress.value = 0;
    _autoscrollPaused.value = false;
    _lyricsTimingSaveTimer?.cancel();
    final offset =
        await DatabaseService.instance.getLyricsTimingOffset(filename);
    if (!isCurrent()) return;
    _timing.load(offset);

    // A streamed track has no file to read tags from, so its lyrics come from
    // the lyrics API. The repository caches to disk, so the local path only
    // costs one read on re-entry.
    final repository = ref.read(songRepositoryProvider);
    final choice = await repository.getLyricsChoice(song);
    if (!isCurrent()) return;
    final content = choice?.text ??
        (song.isRemote
            ? await _fetchOnlineLyricsOrNull(song)
            : await repository.getAutomaticLyrics(song));

    if (!isCurrent()) return;

    final rawParsed = (content == null || content.trim().isEmpty)
        ? const <LyricLine>[]
        : LyricLine.parse(content);
    final parsed = filterMusicalSymbolLines(rawParsed);

    final settings = ref.read(settingsProvider);
    final List<RichLyricLine?> generatedWordLines;
    if (settings.lyricsSimulatedRichSyncEnabled) {
      final generatedWords = RichLyrics.fromLyricLines(
        parsed,
        songDuration: widget.song.duration,
        song: widget.song,
      );
      generatedWordLines = generatedWords.lines;
    } else {
      generatedWordLines = const [];
    }

    setState(() {
      _lyrics = parsed;
      _wordLines = generatedWordLines;
      _rawLyricsContent = content;
      _translatedLyrics = null;
      _hasCachedTranslation = false;
      _isSameLanguage = false;
      _translating = false;
      _hasSynced = parsed.any((l) => l.isSynced);
      _loading = false;
    });
    _rebuildTimings();

    _lyricsSession.load(
      filename: filename,
      content: content,
      duration: widget.song.duration,
      song: widget.song,
      parsedLyrics: parsed,
    );

    final chosenSync = choice?.richSync;
    if (choice == null) {
      unawaited(_loadRichSync(song, generation, parsed));
    } else if (chosenSync != null) {
      final selectedLines = chosenSync.lines
          .where((line) =>
              line.text.trim().isNotEmpty && !containsMusicalSymbol(line.text))
          .toList();
      if (selectedLines.length == parsed.length) {
        setState(() {
          _wordLines = LyricsPane.mergeWordLines(
            local: parsed,
            trueAligned: selectedLines,
            simulatedFallback: generatedWordLines,
            simulateEnabled: settings.lyricsSimulatedRichSyncEnabled,
          );
        });
        _rebuildTimings();
      }
    }

    if (parsed.isNotEmpty) {
      final settings = ref.read(settingsProvider);
      final cached = await DatabaseService.instance.getTranslatedLyrics(
        filename,
        settings.lyricsTargetLanguage,
        sourceContent: content,
      );

      if (!isCurrent()) return;

      if (cached == '[SAME_LANG]' &&
          LingvaTranslateService.lyricsNeedTranslation(
            content ?? '',
            settings.lyricsTargetLanguage,
          )) {
        await DatabaseService.instance.deleteTranslatedLyrics(
          filename,
          settings.lyricsTargetLanguage,
        );
        if (!isCurrent()) return;
        if (settings.lyricsAutoTranslate) {
          unawaited(
            _performTranslation(settings.lyricsTargetLanguage, silent: true),
          );
        }
      } else if (cached == '[SAME_LANG]') {
        setState(() {
          _translatedLyrics = null;
          _hasCachedTranslation = false;
          _isSameLanguage = true;
        });
      } else if (cached != null &&
          cached.trim().isNotEmpty &&
          cached.trim() != content?.trim()) {
        setState(() {
          _translatedLyrics = LyricLine.alignTranslation(
            parsed,
            LyricLine.parse(cached),
          );
          _hasCachedTranslation = true;
          _isSameLanguage = false;
        });
      } else {
        if (cached != null && cached.trim() == content?.trim()) {
          await DatabaseService.instance
              .deleteTranslatedLyrics(filename, settings.lyricsTargetLanguage);
          // Stale entry that duplicates the source blocks the translation UI
          // from rebuilding through the revision notifier.
          if (!isCurrent()) return;
          ref.read(translationRevisionProvider.notifier).bump();
        }
        if (settings.lyricsAutoTranslate &&
            content != null &&
            content.trim().isNotEmpty) {
          _performTranslation(settings.lyricsTargetLanguage, silent: true);
        } else {
          // No cache and not auto-translating — ensure the button is visible
          // until an API round-trip proves the lyrics are already in target.
          if (isCurrent()) {
            setState(() {
              _isSameLanguage = false;
            });
          }
        }
      }
    }

    if (!isCurrent()) return;
    // Land on the right line straight away rather than waiting for the next
    // playhead tick.
    _onPosition(ref.read(audioPlayerManagerProvider).player.position);
  }

  /// Session cache: the pane reloads on every track change, and a track the
  /// user only glanced at should not cost a second lookup to come back to.
  static final Map<String, Future<String?>> _onlineLyrics = {};

  /// Offline is an ordinary state for a local-first player: a failed lookup
  /// shows the empty state instead of leaving the pane loading forever.
  Future<String?> _fetchOnlineLyricsOrNull(Song song) async {
    try {
      return await _fetchOnlineLyrics(song);
    } on Object {
      return null;
    }
  }

  Future<String?> _fetchOnlineLyrics(Song song) {
    final filename = song.filename;
    return _onlineLyrics.putIfAbsent(filename, () async {
      try {
        final saved = await _lrclibService.cachedForSong(song);
        if (saved != null) return saved;
        final result = await _lrclibService.fetchForSong(song);
        final lyrics = result?.lyricsFor();
        if (lyrics == null || lyrics.trim().isEmpty) {
          // Not cached: an offline answer must not become permanent.
          _onlineLyrics.remove(filename);
          return null;
        }
        // Kept on disk so the next play does not re-query, even offline.
        await _lrclibService.saveForSong(song, lyrics);
        _indexSavedRemoteLyrics(song);
        return lyrics;
      } on Object {
        // A lookup that failed outright is not an answer: the next open asks
        // again instead of replaying the error until the app restarts.
        _onlineLyrics.remove(filename);
        rethrow;
      }
    });
  }

  /// Makes lyrics a streamed track just gained searchable immediately.
  ///
  /// The index only ever holds streamed rows that are in the library, and its
  /// remote set does not change when a track gains lyrics, so nothing else would
  /// notice. Without this, a YouTube track could only be found by its lyrics
  /// after the next full library rebuild.
  void _indexSavedRemoteLyrics(Song song) {
    if (!song.isRemote) return;
    if (!ref.read(userDataProvider).isInRemoteLibrary(song.filename)) return;
    unawaited(ref.read(searchServiceProvider).updateSong(song));
  }

  Future<void> _loadRichSync(
    Song song,
    int generation,
    List<LyricLine> local,
  ) async {
    final RichLyrics? rich;
    try {
      rich = await _lrclibService.getRichSync(song);
    } on Object {
      // Word timings are optional; line sync keeps working offline.
      return;
    }
    if (!mounted || _loadGeneration != generation || rich == null) return;
    _applyRichSync(rich, local);
  }

  void _applyRichSync(RichLyrics rich, List<LyricLine> local) {
    if (local.isEmpty) {
      final filteredRich = rich.lines
          .where((line) =>
              line.text.trim().isNotEmpty && !containsMusicalSymbol(line.text))
          .toList();
      if (filteredRich.isEmpty) return;
      final onlineLines = filteredRich
          .map((line) => LyricLine(
                time: line.start,
                text: line.text,
                isSynced: true,
              ))
          .toList();
      final hasTrue = LyricsPane.hasTrueWordSync(filteredRich);
      final List<RichLyricLine?> wordLines;
      if (hasTrue) {
        wordLines = filteredRich;
      } else if (ref.read(settingsProvider).lyricsSimulatedRichSyncEnabled) {
        wordLines = RichLyrics.fromLyricLines(
          onlineLines,
          songDuration: widget.song.duration,
          song: widget.song,
        ).lines;
      } else {
        wordLines = filteredRich;
      }
      setState(() {
        _lyrics = onlineLines;
        _wordLines = wordLines;
        _hasSynced = true;
        _loading = false;
      });
      _rebuildTimings();
      _onPosition(ref.read(audioPlayerManagerProvider).player.position);
      return;
    }

    final aligned = LyricsPane.alignRichLyrics(local, rich);
    if (aligned.whereType<RichLyricLine>().isEmpty) return;
    final merged = LyricsPane.mergeWordLines(
      local: local,
      trueAligned: aligned,
      simulatedFallback: _wordLines,
      simulateEnabled:
          ref.read(settingsProvider).lyricsSimulatedRichSyncEnabled,
    );
    // A line-only payload or a full mismatch must not wipe the simulated
    // first paint.
    if (!LyricsPane.hasTrueWordSync(merged)) return;

    setState(() {
      _wordLines = merged;
    });
    _rebuildTimings();

    _onPosition(ref.read(audioPlayerManagerProvider).player.position);
  }

  Future<void> _findLyricsOnline() async {
    final song = widget.song;
    final chosen = await showLyricsSearchSheet(context, song: song);
    if (chosen == null || !mounted) return;

    try {
      await ref.read(songsProvider.notifier).saveLyricsChoice(song, chosen);
      if (mounted) {
        appSnack(context, context.l10n.lyricsSaved, tone: AppTone.success);
      }
    } catch (e) {
      if (mounted) {
        appSnack(
          context,
          context.l10n.lyricsSaveError('$e'),
          tone: AppTone.danger,
        );
      }
    }
  }

  Future<void> _openTranslationSheet() async {
    final filename = widget.song.filename;
    final config = await showLyricsTranslationSheet(
      context,
      currentSongTitle: widget.song.title,
      hasCachedTranslation: _hasCachedTranslation,
    );

    if (config == null || !mounted || _loadedFilename != filename) return;

    if (config.clearCache) {
      await DatabaseService.instance.deleteTranslatedLyrics(filename);
      if (!mounted || _loadedFilename != filename) return;
      setState(() {
        _translatedLyrics = null;
        _hasCachedTranslation = false;
        _isSameLanguage = false;
      });
      if (!mounted) return;
      ref.read(translationRevisionProvider.notifier).bump();
      if (mounted) {
        appSnack(
          context,
          context.l10n.lyricsTranslationCleared,
          tone: AppTone.info,
        );
      }
      return;
    }

    if (config.translateNow) {
      await _performTranslation(config.targetLanguage);
    } else {
      // Language/mode changed without explicit translate — refresh cached
      // translation for the new target so subtext/replace switches instantly.
      await _reloadTranslation();
    }
  }

  Future<void> _reloadTranslation() async {
    final filename = widget.song.filename;
    final content = _rawLyricsContent;
    if (content == null || content.trim().isEmpty || _lyrics == null) return;
    if (!mounted) return;
    final targetLang = ref.read(settingsProvider).lyricsTargetLanguage;
    final cached = await DatabaseService.instance.getTranslatedLyrics(
      filename,
      targetLang,
      sourceContent: content,
    );
    if (!mounted || _loadedFilename != filename) return;
    if (cached == '[SAME_LANG]') {
      if (!LingvaTranslateService.lyricsNeedTranslation(content, targetLang)) {
        setState(() {
          _translatedLyrics = null;
          _hasCachedTranslation = false;
          _isSameLanguage = true;
        });
        return;
      }
      await DatabaseService.instance.deleteTranslatedLyrics(
        filename,
        targetLang,
      );
    }
    if (cached == null ||
        cached.trim().isEmpty ||
        cached.trim() == content.trim()) {
      if (cached != null && cached.trim() == content.trim()) {
        await DatabaseService.instance
            .deleteTranslatedLyrics(filename, targetLang);
        if (!mounted) return;
        ref.read(translationRevisionProvider.notifier).bump();
      }
      if (!mounted) return;
      setState(() {
        _translatedLyrics = null;
        _hasCachedTranslation = false;
        _isSameLanguage = false;
      });
      if (!mounted) return;
      final settings = ref.read(settingsProvider);
      if (settings.lyricsAutoTranslate) {
        _performTranslation(targetLang, silent: true);
      }
      return;
    }
    setState(() {
      _translatedLyrics = LyricLine.alignTranslation(
        _lyrics ?? const <LyricLine>[],
        LyricLine.parse(cached),
      );
      _hasCachedTranslation = true;
      _isSameLanguage = false;
    });
  }

  Future<void> _performTranslation(String targetLang,
      {bool silent = false}) async {
    final filename = widget.song.filename;
    final content = _rawLyricsContent;
    if (content == null || content.trim().isEmpty) return;

    final cached = await DatabaseService.instance.getTranslatedLyrics(
      filename,
      targetLang,
      sourceContent: content,
    );
    if (!mounted || _loadedFilename != filename) return;

    if (cached == '[SAME_LANG]') {
      if (!LingvaTranslateService.lyricsNeedTranslation(content, targetLang)) {
        if (!mounted) return;
        setState(() {
          _translatedLyrics = null;
          _hasCachedTranslation = false;
          _isSameLanguage = true;
        });
        return;
      }
      await DatabaseService.instance.deleteTranslatedLyrics(
        filename,
        targetLang,
      );
    }

    if (cached != null &&
        cached.trim().isNotEmpty &&
        cached.trim() != content.trim()) {
      if (!mounted) return;
      setState(() {
        _translatedLyrics = LyricLine.alignTranslation(
          _lyrics ?? const <LyricLine>[],
          LyricLine.parse(cached),
        );
        _hasCachedTranslation = true;
        _isSameLanguage = false;
      });
      return;
    }

    setState(() {
      _translating = true;
    });

    try {
      // Deep module: per-line cap (3s) so fallback does not stall.
      final result = await _lyricsSession.translate(
        filename: filename,
        targetLang: targetLang,
        content: content,
        lyrics: _lyrics,
        perLineCap: const Duration(seconds: 3),
      );
      if (!mounted || _loadedFilename != filename) return;

      if (result.isSameLanguage) {
        if (!silent) {
          appSnack(
            context,
            context.l10n.lyricsAlreadyTranslated,
            tone: AppTone.info,
          );
        }
        setState(() {
          _translatedLyrics = null;
          _hasCachedTranslation = false;
          _isSameLanguage = true;
        });
        if (!mounted) return;
        ref.read(translationRevisionProvider.notifier).bump();
      } else if (result.lines != null) {
        setState(() {
          _translatedLyrics = result.lines;
          _hasCachedTranslation = result.isCached || true;
          _isSameLanguage = false;
        });
        if (!mounted) return;
        ref.read(translationRevisionProvider.notifier).bump();
        if (!silent) {
          appSnack(
            context,
            context.l10n.lyricsTranslated,
            tone: AppTone.success,
          );
        }
      } else {
        if (!silent) {
          appSnack(
            context,
            context.l10n.lyricsTranslateError,
            tone: AppTone.danger,
          );
        }
      }
    } catch (e) {
      // Auto-translate runs on every track change, so a failure there (usually
      // being offline) stays quiet; only an explicit request reports it.
      if (mounted && !silent) {
        final lang = targetLang;
        appSnack(
          context,
          _isNetworkError(e)
              ? context.l10n.lyricsTranslateOffline
              : context.l10n.lyricsTranslationFailed('$e'),
          tone: AppTone.danger,
          actionLabel: context.l10n.actionRetry,
          onAction: () => _performTranslation(lang),
          duration: const Duration(seconds: 5),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _translating = false;
        });
      }
    }
  }

  static bool _isNetworkError(Object error) =>
      error is SocketException ||
      error is HttpException ||
      error is TimeoutException ||
      error is TlsException;

  void _openTimingOffset() {
    setState(() => _timingControlVisible = !_timingControlVisible);
  }

  /// Every committed edit from either timing surface lands here: the slider, the
  /// nudge keys, the playhead snap and a rung switch.
  ///
  /// Previewing against the live playhead before persisting is the point — the
  /// user is listening while they adjust, and a write that only lands on release
  /// would show the change a beat after they made it.
  void _onLyricsTimingChanged(double seconds) {
    if (!mounted) return;
    _onPosition(ref.read(audioPlayerManagerProvider).player.position);
    _lyricsTimingSaveTimer?.cancel();
    _lyricsTimingSaveTimer = Timer(const Duration(seconds: 2), () {
      DatabaseService.instance.setLyricsTimingOffset(
        widget.song.filename,
        seconds,
      );
    });
  }

  void _openTimingSheet() {
    final lyrics = _lyrics;
    final activeIndex = _activity.value.anchor;
    final hasActiveLine = _hasSynced &&
        activeIndex >= 0 &&
        lyrics != null &&
        activeIndex < lyrics.length;
    showLyricsTimingSheet(
      context,
      controller: _timing,
      accent: widget.accent,
      canSync: hasActiveLine,
      playheadPosition: () =>
          ref.read(audioPlayerManagerProvider).player.position,
      activeLineTime: () {
        if (lyrics == null ||
            activeIndex < 0 ||
            activeIndex >= lyrics.length ||
            !lyrics[activeIndex].isSynced) {
          return null;
        }
        return lyrics[activeIndex].time;
      },
    );
  }

  void _seekToLyric(Duration lyricTime) {
    ref.read(audioPlayerManagerProvider).player.seek(
          undoLyricsTimingOffset(lyricTime, _timing.seconds),
        );
  }

  void _maybeAutoScroll(int index) {
    final since = _lastManualScroll;
    if (since != null) {
      if (DateTime.now().difference(since) < _manualScrollGrace) {
        return;
      }
      _lastManualScroll = null;
      _autoscrollPaused.value = false;
    }

    final requestId = ++_scrollRequestId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _alignToLine(index, requestId, attempt: 0);
    });
  }

  /// Scrolls the active line to the anchor.
  ///
  /// Lines further off-screen are not laid out yet by the lazy [ListView], so
  /// their [GlobalKey] has no context. In that case the line's offset is only
  /// known approximately: [LyricsLine] is ~54px but subtext translations and
  /// wrapped lines are taller, so a fixed estimate always runs short of the
  /// real position. Each retry therefore pushes the viewport further down
  /// rather than re-requesting the same spot (which would stall forever), and
  /// the attempt budget bounds the whole thing. Once the line is actually
  /// built, [RenderAbstractViewport.getOffsetToReveal] pins it exactly.
  Future<void> _alignToLine(
    int index,
    int requestId, {
    required int attempt,
  }) async {
    if (!mounted || requestId != _scrollRequestId) {
      return;
    }

    // No viewport is "not ready yet", not failure: a bottom-bar seek lands before
    // the list attaches, and nothing re-requests the scroll.
    if (!_scrollController.hasClients) {
      if (attempt >= _maxAlignAttempts || !widget.paneVisible.value) return;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _alignToLine(index, requestId, attempt: attempt + 1),
      );
      return;
    }

    final ctx = _lineKeys[index]?.currentContext;
    final box = ctx?.findRenderObject() as RenderBox?;
    final viewport = box == null ? null : RenderAbstractViewport.maybeOf(box);

    if (box == null || viewport == null) {
      if (attempt >= _maxAlignAttempts) return;
      final pos = _scrollController.position;
      final target = LyricsPane.scrollAttemptOffset(
        index: index,
        attempt: attempt,
        actionStripHeight:
            widget.compact ? PlayerTokens.s2 : _actionStripHeight,
        estimatedLineHeight:
            widget.compact ? _compactEstimatedLineHeight : _estimatedLineHeight,
        activeLineAnchor: _activeLineAnchor,
        retryViewportStep: _alignRetryViewportStep,
        viewport: pos.viewportDimension,
        minExtent: pos.minScrollExtent,
        maxExtent: pos.maxScrollExtent,
        currentOffset: pos.pixels,
      );
      if ((target - pos.pixels).abs() >= 1) pos.jumpTo(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _alignToLine(index, requestId, attempt: attempt + 1);
      });
      return;
    }

    // Deliberately not Scrollable.ensureVisible: it walks *every* enclosing
    // scrollable, so from inside the shell's PageView it would drag the user
    // back to this pane whenever a line changed while they were on another.
    // RenderAbstractViewport.maybeOf stops at our own ListView.
    final position = _scrollController.position;
    final target = viewport
        .getOffsetToReveal(box, _activeLineAnchor)
        .offset
        .clamp(position.minScrollExtent, position.maxScrollExtent);

    final delta = target - position.pixels;
    if (delta.abs() < 1) return;

    // Tickers are off while the pager moves: an animation would hold the rows
    // at their old place until it settles.
    if (!TickerMode.getValuesNotifier(context).value.enabled) {
      position.jumpTo(target);
      return;
    }

    // Only short hops cascade; a long jump or one landing mid-cascade falls
    // back to a plain animated scroll so rows never fight over their offsets.
    if (!_cascade.isAnimating && delta.abs() <= position.viewportDimension) {
      _cascadeFrom = index;
      _cascadeDelta = delta;
      _autoScrolling = true;
      position.jumpTo(target);
      _autoScrolling = false;
      _cascade.forward(from: 0);
      return;
    }

    _autoScrolling = true;
    try {
      await _scrollController.animateTo(
        target,
        duration: PlayerTokens.dLyricsScroll,
        curve: PlayerTokens.cLyricsScroll,
      );
    } finally {
      _autoScrolling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    // Lyrics live in the audio file, not in provider state, so a write
    // elsewhere is invisible from here. The revision counter is the signal.
    ref.listen(lyricsRevisionProvider, (_, __) => _load());
    ref.listen(translationRevisionProvider, (_, __) => _reloadTranslation());
    ref.listen(
      settingsProvider.select((s) => s.lyricsTargetLanguage),
      (_, __) => _reloadTranslation(),
    );

    ref.listen(
      settingsProvider.select((s) => s.lyricsSimulatedRichSyncEnabled),
      (_, enabled) {
        // Disabling needs no state change: the build filters simulated lines
        // out while true lines keep rendering. Enabling fills only the gaps
        // so true word-sync is never replaced by estimation.
        if (!enabled) return;
        final lyrics = _lyrics;
        if (lyrics == null || lyrics.isEmpty) return;
        var needsFill = false;
        for (var i = 0; i < lyrics.length; i++) {
          if (!lyrics[i].isSynced) continue;
          final current = i < _wordLines.length ? _wordLines[i] : null;
          if (current == null || current.words.isEmpty) {
            needsFill = true;
            break;
          }
        }
        if (!needsFill) return;
        final generated = RichLyrics.fromLyricLines(
          lyrics,
          songDuration: widget.song.duration,
          song: widget.song,
        );
        setState(() {
          final merged = <RichLyricLine?>[];
          for (var i = 0; i < lyrics.length; i++) {
            final current = i < _wordLines.length ? _wordLines[i] : null;
            if (current != null &&
                current.words.isNotEmpty &&
                !current.isSimulated) {
              merged.add(current);
              continue;
            }
            final simulated =
                i < generated.lines.length ? generated.lines[i] : null;
            merged.add(
              simulated != null && simulated.words.isNotEmpty
                  ? simulated
                  : current,
            );
          }
          _wordLines = merged;
        });
        _rebuildTimings();
      },
    );

    final hasContent =
        _rawLyricsContent != null && _rawLyricsContent!.trim().isNotEmpty;
    // Show the button whenever we have lyrics, except when an API round-trip
    // proved the whole file is already in the target language (SAME_LANG).
    // For mixed-language lyrics we keep the button and splice per-line.
    final showTranslateButton =
        _hasCachedTranslation || (hasContent && !_isSameLanguage);

    // On a narrow window the timing slider plus every action overflows the
    // pane, so the strip collapses to just the slider and its close toggle
    // while the slider is open. The reserve at the top of the list is
    // unchanged — only what sits inside it swaps.
    final compact = WideLayout.isCompact(context);
    final stripCollapsed = compact && _timingControlVisible;

    return Stack(
      children: [
        Positioned.fill(
          child: ProgressiveEdgeFade(
            child: ScrollConfiguration(
              behavior: _noScrollbars,
              child: _buildContent(context),
            ),
          ),
        ),
        // Kept inside the pane rather than in the shell header: the shell owns
        // the chrome, and this action belongs to the lyrics view alone. The
        // list reserves [_actionStripHeight] at the top so no lyric ever passes
        // underneath it.
        if (!widget.compact)
          Positioned(
            top: PlayerTokens.s1,
            right: PlayerTokens.s3,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!stripCollapsed && showTranslateButton)
                  IconButton(
                    icon: _translating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            _hasCachedTranslation
                                ? Icons.g_translate_rounded
                                : Icons.translate_rounded,
                          ),
                    color: _hasCachedTranslation
                        ? widget.accent
                        : Colors.white
                            .withValues(alpha: PlayerTokens.aSecondary),
                    tooltip: context.l10n.lyricsTranslateTitle,
                    onPressed: _translating ? null : _openTranslationSheet,
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Scoped to the button: the tint is the only thing here that
                    // depends on the value being non-zero, and rebuilding the pill
                    // with it would restart its own animation on every nudge.
                    AnimatedBuilder(
                      animation: _timing,
                      builder: (context, _) => IconButton(
                        icon: Icon(
                          _timingControlVisible
                              ? Icons.close_rounded
                              : Icons.tune_rounded,
                        ),
                        color: _timing.seconds == 0
                            ? Colors.white
                                .withValues(alpha: PlayerTokens.aSecondary)
                            : widget.accent,
                        tooltip: _timingControlVisible
                            ? context.l10n.lyricsHideTimingTooltip
                            : context.l10n.lyricsAdjustTimingTooltip,
                        onPressed: _openTimingOffset,
                        onLongPress: _openTimingSheet,
                      ),
                    ),
                    AnimatedSize(
                      duration: PlayerTokens.dFast,
                      curve: PlayerTokens.cStandard,
                      child: _timingControlVisible
                          ? LyricsTimingControl(
                              controller: _timing,
                              accent: widget.accent,
                              onOpenSheet: _openTimingSheet,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
                if (!stripCollapsed)
                  IconButton(
                    icon: const Icon(Icons.travel_explore_rounded),
                    color:
                        Colors.white.withValues(alpha: PlayerTokens.aSecondary),
                    tooltip: context.l10n.lyricsFindOnline,
                    onPressed: _findLyricsOnline,
                  ),
              ],
            ),
          ),
        Positioned(
          bottom: PlayerTokens.s4,
          left: 0,
          right: 0,
          child: Center(
            child: ValueListenableBuilder<bool>(
              valueListenable: _autoscrollPaused,
              builder: (context, paused, _) => LyricsResumeButton(
                visible: paused && _hasSynced,
                accent: widget.accent,
                onTap: _resumeAutoscroll,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildContent(BuildContext context) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 2.4),
        ),
      );
    }

    final lyrics = _lyrics ?? const <LyricLine>[];
    if (lyrics.isEmpty) return _buildEmptyState(context);

    final settings = ref.watch(settingsProvider.select((s) => (
          lyricsSimulatedRichSyncEnabled: s.lyricsSimulatedRichSyncEnabled,
          lyricsTranslationMode: s.lyricsTranslationMode,
        )));
    final simulateEnabled = settings.lyricsSimulatedRichSyncEnabled;

    // Rebuilds when the singing moves on or a gap opens — not on every tick of
    // the playhead.
    return RepaintBoundary(
        child: ListenableBuilder(
      listenable: Listenable.merge([_activity, _gapSlot]),
      builder: (context, _) {
        final activity = _activity.value;
        final gapSlot = _gapSlot.value;

        return LayoutBuilder(builder: (context, constraints) {
          final fontSize = widget.compact
              ? null
              : LyricsLine.fontSizeForWidth(constraints.maxWidth);
          return ListView.builder(
            controller: _scrollController,
            physics: const MotionScrollPhysics(),
            // Top padding is deliberately small: the first lines belong near the
            // top of the pane, not floating mid-screen. It only clears the
            // find-lyrics button. The tall bottom padding is what lets the last
            // lines still scroll up to the anchor.
            padding: EdgeInsets.only(
              top: widget.compact ? PlayerTokens.s2 : _actionStripHeight,
              bottom: MediaQuery.of(context).size.height * 0.22,
            ),
            itemCount: lyrics.length,
            itemBuilder: (context, index) {
              final line = lyrics[index];
              final key = _lineKeys.putIfAbsent(index, () => GlobalKey());

              String? lineTranslation;
              if (_translatedLyrics != null &&
                  index < _translatedLyrics!.length) {
                final translated = _translatedLyrics![index];
                // Lines the service left untouched (already in the target
                // language) carry their original text as "translation" — do not
                // duplicate it as subtext underneath itself.
                if (translated != null &&
                    translated.text.trim().isNotEmpty &&
                    translated.text.trim() != line.text.trim()) {
                  lineTranslation = translated.text;
                }
              }

              final wordLine = LyricsPane.effectiveWordLine(
                index < _wordLines.length ? _wordLines[index] : null,
                simulateEnabled,
              );
              final isActive = activity.isActive(index);
              final lineTime = _lineStart(index, simulateEnabled);
              // Every sounding line follows the playhead, so a harmony written
              // as its own line wipes alongside the lead instead of freezing.
              final follows =
                  isActive && wordLine != null && wordLine.words.isNotEmpty;

              // The playhead goes in as a listenable: only the words being
              // sung rebuild on it, never the line around them.
              final lyricWidget = KeyedSubtree(
                key: key,
                child: LyricsLine(
                  text: line.text,
                  translatedText: lineTranslation,
                  translationMode: settings.lyricsTranslationMode,
                  isActive: isActive,
                  isPlayed: follows || activity.isPlayed(index),
                  hasTime: line.isSynced,
                  activeColor: widget.accent,
                  glowIntensity: isActive ? 1.0 : 0.0,
                  distance: follows ? 0 : activity.distanceFrom(index),
                  playback: _playbackPosition,
                  wordLine: wordLine,
                  onTap: () => _seekToLyric(lineTime),
                  compact: widget.compact,
                  fontSize: fontSize,
                ),
              );

              // AnimatedSize on every row so opening/closing a gap grows and
              // shrinks the reserved space instead of popping the list.
              final row = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedSize(
                    duration: PlayerTokens.dLyricsLoaderTransition,
                    curve: PlayerTokens.cLyricsLoader,
                    alignment: Alignment.topCenter,
                    child: gapSlot == index
                        ? Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: PlayerTokens.s5,
                              vertical: PlayerTokens.s3,
                            ),
                            // The only thing in the pane that follows the
                            // playhead continuously, and it rebuilds nothing
                            // but itself.
                            child: ValueListenableBuilder<double>(
                              valueListenable: _gapProgress,
                              builder: (context, progress, _) =>
                                  ValueListenableBuilder<bool>(
                                valueListenable: ref
                                    .read(audioPlayerManagerProvider)
                                    .playingNotifier,
                                builder: (context, playing, _) => TickerMode(
                                  enabled: playing,
                                  child: LyricsGapLoader(
                                    progress: progress,
                                    accent: widget.accent,
                                  ),
                                ),
                              ),
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                  lyricWidget,
                ],
              );

              return RepaintBoundary(
                  child: AnimatedBuilder(
                animation: _cascade,
                child: row,
                builder: (context, child) {
                  final steps = (index - _cascadeFrom)
                      .clamp(0, PlayerTokens.lyricsCascadeMaxSteps);
                  final total = _cascadeTotal.inMicroseconds;
                  final start =
                      (_cascadeStagger * steps).inMicroseconds / total;
                  final span =
                      PlayerTokens.dLyricsCascade.inMicroseconds / total;
                  final t = PlayerTokens.cLyricsCascade.transform(
                    ((_cascade.value - start) / span).clamp(0.0, 1.0),
                  );
                  return Transform.translate(
                    offset: Offset(0, _cascadeDelta * (1 - t)),
                    child: child,
                  );
                },
              ));
            },
          );
        });
      },
    ));
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(PlayerTokens.s6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lyrics_outlined,
              size: 44,
              color: Colors.white.withValues(alpha: PlayerTokens.aTertiary),
            ),
            const SizedBox(height: PlayerTokens.s3),
            Text(
              context.l10n.lyricsEmptyTitle,
              style: PlayerTokens.paneTitle(context),
            ),
            const SizedBox(height: PlayerTokens.s1),
            Text(
              context.l10n.lyricsEmptySubtitle,
              textAlign: TextAlign.center,
              style: PlayerTokens.trackSubtitle(context),
            ),
            const SizedBox(height: PlayerTokens.s5),
            FilledButton.icon(
              onPressed: _findLyricsOnline,
              icon: const Icon(Icons.travel_explore_rounded, size: 18),
              label: Text(context.l10n.lyricsFindOnline),
              style: FilledButton.styleFrom(
                backgroundColor: widget.accent,
                foregroundColor: PlayerTokens.onAccent(widget.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RichCursor {
  final RichLyricLine line;
  int cursor = 0;
  _RichCursor(this.line);

  List<RichLyricWord> get remainingWords =>
      cursor < line.words.length ? line.words.sublist(cursor) : const [];
}
