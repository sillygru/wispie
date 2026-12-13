import 'dart:math' as math;
import 'dart:ui' as ui show Gradient;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../domain/models/rich_lyrics.dart';
import '../tokens/player_tokens.dart';

/// Lyric ink is tinted from the cover accent so the text belongs to the
/// cover-derived theme: lit text is the accent lifted toward white for
/// legibility, resting text a pale wash of it.
Color lyricsLitInk(Color accent) => Color.lerp(accent, Colors.white, 0.35)!;
Color lyricsDimInk(Color accent) => Color.lerp(Colors.white, accent, 0.5)!;

/// Vocal voice alignment for lead, backing, or multi-singer lines.
enum LyricsVoiceAlignment {
  lead,
  backing,
  duet,
}

/// Renders one lyric line with dynamic scale, vocal alignment, and smooth
/// word-level karaoke highlighting and wobble physics.
class LyricsLine extends StatelessWidget {
  final String text;
  final String? translatedText;
  final String? translationMode;
  final bool isActive;
  final bool isPlayed;
  final bool hasTime;
  final Color activeColor;
  final double glowIntensity;
  final Duration playbackPosition;
  final RichLyricLine? wordLine;
  final VoidCallback? onTap;

  /// Signed line distance from the active line; drives the opacity falloff.
  final int distance;

  /// Sidebar sizing: smaller type and tighter rows.
  final bool compact;

  /// Overrides the default type size, for panes that scale it to their width.
  final double? fontSize;

  double get _fontSize =>
      fontSize ??
      (compact
          ? PlayerTokens.lyricsFontSizeCompact
          : PlayerTokens.lyricsFontSize);

  const LyricsLine({
    super.key,
    required this.text,
    this.translatedText,
    this.translationMode,
    required this.isActive,
    required this.isPlayed,
    required this.hasTime,
    required this.activeColor,
    required this.glowIntensity,
    this.playbackPosition = Duration.zero,
    this.wordLine,
    this.onTap,
    this.distance = 0,
    this.compact = false,
    this.fontSize,
  });

  /// Type size for a full lyrics pane of [width].
  static double fontSizeForWidth(double width) =>
      (width * PlayerTokens.lyricsFontWidthRatio).clamp(
        PlayerTokens.lyricsFontSize,
        PlayerTokens.lyricsFontSizeMax,
      );

  static LyricsVoiceAlignment detectAlignment(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return LyricsVoiceAlignment.lead;

    if (trimmed.startsWith('(Both)') ||
        trimmed.startsWith('(All)') ||
        trimmed.startsWith('[Both]') ||
        trimmed.startsWith('[All]')) {
      return LyricsVoiceAlignment.duet;
    }

    if ((trimmed.startsWith('(') && trimmed.endsWith(')')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      return LyricsVoiceAlignment.backing;
    }

    return LyricsVoiceAlignment.lead;
  }

  @override
  Widget build(BuildContext context) {
    final translation = translatedText?.trim();
    final showSubtext = translationMode == 'subtext' &&
        translation != null &&
        translation.isNotEmpty;
    final isReplace = translationMode == 'replace' &&
        translation != null &&
        translation.isNotEmpty;
    final primaryText = isReplace ? translation : text;
    final double baseOpacity = isPlayed
        ? PlayerTokens.lyricsPlayedOpacity
        : PlayerTokens.lyricsInactiveOpacity;
    final double targetOpacity = isActive
        ? PlayerTokens.lyricsActiveOpacity
        : (baseOpacity -
                PlayerTokens.lyricsDistanceFalloff *
                    math.max(0, distance.abs() - 1))
            .clamp(PlayerTokens.lyricsMinOpacity, 1.0);

    final alignment = detectAlignment(primaryText);
    final textAlign = switch (alignment) {
      LyricsVoiceAlignment.lead => TextAlign.left,
      LyricsVoiceAlignment.backing => TextAlign.right,
      LyricsVoiceAlignment.duet => TextAlign.center,
    };
    final crossAxisAlignment = switch (alignment) {
      LyricsVoiceAlignment.lead => CrossAxisAlignment.start,
      LyricsVoiceAlignment.backing => CrossAxisAlignment.end,
      LyricsVoiceAlignment.duet => CrossAxisAlignment.center,
    };
    final scaleAlignment = switch (alignment) {
      LyricsVoiceAlignment.lead => Alignment.centerLeft,
      LyricsVoiceAlignment.backing => Alignment.centerRight,
      LyricsVoiceAlignment.duet => Alignment.center,
    };

    // Focus is carried by the opacity ladder alone: blurring unfocused lines
    // cost a saveLayer per line inside a scrolling list for a cue opacity
    // already gives. The opacity is tweened rather than a layer so word spans,
    // which bake it into their colours, ease along with plain text.
    // Farther lines settle a beat later, so a line change ripples outward
    // from the active line instead of every row snapping in unison.
    final Duration ripple = PlayerTokens.dLyricsLine +
        PlayerTokens.dLyricsLineRipple * math.min(distance.abs(), 6);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: targetOpacity),
      duration: ripple,
      curve: PlayerTokens.cLyricsLine,
      builder: (context, lineOpacity, _) => AnimatedSlide(
        offset: isActive ? const Offset(0, -0.04) : Offset.zero,
        duration: ripple,
        curve: PlayerTokens.cLyricsLine,
        child: AnimatedScale(
          scale: isActive
              ? PlayerTokens.lyricsActiveScale
              : PlayerTokens.lyricsInactiveScale,
          alignment: scaleAlignment,
          duration: ripple,
          curve: PlayerTokens.cLyricsLine,
          child: AnimatedContainer(
            duration: PlayerTokens.dLyricsLine,
            curve: PlayerTokens.cLyricsLine,
            padding: EdgeInsets.symmetric(
              horizontal: compact ? PlayerTokens.s2 : PlayerTokens.s4,
              vertical: compact ? PlayerTokens.s1 : PlayerTokens.s4,
            ),
            child: InkWell(
              onTap: hasTime ? onTap : null,
              borderRadius: PlayerTokens.brMd,
              child: AnimatedDefaultTextStyle(
                duration: ripple,
                curve: PlayerTokens.cLyricsLine,
                style: TextStyle(
                  fontSize: _fontSize,
                  fontWeight: FontWeight.w800,
                  color: (isActive
                          ? lyricsLitInk(activeColor)
                          : lyricsDimInk(activeColor))
                      .withValues(alpha: lineOpacity),
                  height: 1.28,
                  letterSpacing: -0.4,
                  // A zero-strength shadow still costs an extra blurred text
                  // draw per row, so unlit rows carry none at all.
                  shadows: glowIntensity <= 0
                      ? null
                      : [
                          Shadow(
                            color: activeColor.withValues(
                              alpha: 0.35 * glowIntensity,
                            ),
                            blurRadius: 18 * glowIntensity,
                          ),
                        ],
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: crossAxisAlignment,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ..._buildLyricLines(primaryText, lineOpacity, textAlign),
                      if (showSubtext) ...[
                        const SizedBox(height: PlayerTokens.s1),
                        Text(
                          translation,
                          textAlign: textAlign,
                          style: TextStyle(
                            fontSize:
                                _fontSize * PlayerTokens.lyricsTranslationScale,
                            fontWeight: FontWeight.w500,
                            color: isActive
                                ? activeColor.withValues(alpha: 0.88)
                                : lyricsDimInk(activeColor).withValues(
                                    alpha: isPlayed ? 0.50 : 0.30,
                                  ),
                            height: 1.22,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildLyricLines(
    String primaryText,
    double lineOpacity,
    TextAlign textAlign,
  ) {
    final isDuetTag = primaryText.trim().startsWith('(Both)') ||
        primaryText.trim().startsWith('(All)') ||
        primaryText.trim().startsWith('[Both]') ||
        primaryText.trim().startsWith('[All]');

    final timedLine = wordLine;
    final translation = translatedText?.trim();
    final isReplace = translationMode == 'replace' &&
        translation != null &&
        translation.isNotEmpty;

    if (!isReplace && timedLine != null && timedLine.words.isNotEmpty) {
      if (!isDuetTag &&
          primaryText.contains('(') &&
          primaryText.contains(')')) {
        final mainWords = <RichLyricWord>[];
        final backingWords = <RichLyricWord>[];
        var inParen = false;

        for (final word in timedLine.words) {
          final hasOpen = word.text.contains('(');
          final hasClose = word.text.contains(')');

          if (hasOpen && !hasClose) {
            inParen = true;
            backingWords.add(word);
          } else if (hasClose && inParen) {
            backingWords.add(word);
            inParen = false;
          } else if (inParen || (hasOpen && hasClose)) {
            backingWords.add(word);
          } else {
            mainWords.add(word);
          }
        }

        if (mainWords.isNotEmpty && backingWords.isNotEmpty) {
          return [
            _buildWordSpans(mainWords, lineOpacity, textAlign,
                isBacking: false),
            const SizedBox(height: PlayerTokens.s1),
            _buildWordSpans(backingWords, lineOpacity * 0.88, textAlign,
                isBacking: true),
          ];
        } else if (mainWords.isEmpty && backingWords.isNotEmpty) {
          return [
            _buildWordSpans(backingWords, lineOpacity * 0.88, textAlign,
                isBacking: true),
          ];
        }
      }

      return [
        _buildWordSpans(timedLine.words, lineOpacity, textAlign,
            isBacking: false),
      ];
    }

    // Static text path
    if (!isDuetTag && primaryText.contains('(') && primaryText.contains(')')) {
      final backingMatches = RegExp(r'\([^)]+\)').allMatches(primaryText);
      if (backingMatches.isNotEmpty) {
        final backingText = backingMatches.map((m) => m.group(0)!).join(' ');
        final mainText =
            primaryText.replaceAll(RegExp(r'\s*\([^)]+\)\s*'), ' ').trim();

        final backingStyle = TextStyle(
          fontSize: _fontSize * 0.72,
          fontWeight: FontWeight.w600,
          color:
              lyricsDimInk(activeColor).withValues(alpha: lineOpacity * 0.88),
          height: 1.25,
          letterSpacing: -0.2,
        );

        if (mainText.isNotEmpty && backingText.isNotEmpty) {
          return [
            Text(mainText, textAlign: textAlign),
            const SizedBox(height: PlayerTokens.s1),
            Text(backingText, textAlign: textAlign, style: backingStyle),
          ];
        } else if (mainText.isEmpty && backingText.isNotEmpty) {
          return [
            Text(backingText, textAlign: textAlign, style: backingStyle),
          ];
        }
      }
    }

    return [
      Text(primaryText, textAlign: textAlign),
    ];
  }

  Widget _buildWordSpans(
    List<RichLyricWord> words,
    double lineOpacity,
    TextAlign textAlign, {
    required bool isBacking,
  }) {
    final style = isBacking
        ? TextStyle(
            fontSize: _fontSize * 0.72,
            fontWeight: FontWeight.w600,
            height: 1.25,
            letterSpacing: -0.2,
            color: lyricsDimInk(activeColor).withValues(alpha: lineOpacity),
          )
        : TextStyle(
            fontSize: _fontSize,
            fontWeight: FontWeight.w800,
            height: 1.28,
            letterSpacing: -0.4,
            color: lyricsDimInk(activeColor).withValues(alpha: lineOpacity),
          );

    // Focus eases the lit layer out when the line hands off, so sung words
    // fade back into the resting ink instead of snapping off.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: isActive ? 1.0 : 0.0),
      duration: isActive ? PlayerTokens.dFast : PlayerTokens.dLyricsLine,
      curve: PlayerTokens.cLyricsLine,
      builder: (context, focus, _) {
        final position = playbackPosition;
        final spans = <InlineSpan>[];
        final sustainUntil = _sustainRuns(words);

        for (var index = 0; index < words.length; index++) {
          final word = words[index];
          final wordSuffix = index < words.length - 1
              ? (word.text.endsWith('-') ? '' : ' ')
              : '';

          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: _LyricWordWidget(
                word: word,
                position: position,
                activeColor: activeColor,
                lineOpacity: lineOpacity,
                focus: focus,
                wordSuffix: wordSuffix,
                textStyle: style,
                sustainUntil: sustainUntil[index],
              ),
            ),
          );
        }

        return Text.rich(
          TextSpan(children: spans),
          textAlign: textAlign,
        );
      },
    );
  }

  /// For each held word, when its run of consecutive held words ends; null for
  /// words that get the plain wipe.
  ///
  /// A word is held only if it is long both absolutely and against the line's
  /// own pace. Back-to-back held words share one release, so the swell carries
  /// across them instead of settling and restarting on every word.
  static List<Duration?> _sustainRuns(List<RichLyricWord> words) {
    final result = List<Duration?>.filled(words.length, null);
    if (words.isEmpty) return result;
    final sorted = [for (final w in words) w.duration.inMicroseconds]..sort();
    final median = sorted[sorted.length ~/ 2];
    final minUs = math.max(
      PlayerTokens.dLyricsSustainThreshold.inMicroseconds,
      (median * PlayerTokens.lyricsSustainRelativeRatio).round(),
    );
    bool held(RichLyricWord w) =>
        w.duration.inMicroseconds >= minUs &&
        w.text.trim().characters.length > 1;

    for (var i = words.length - 1; i >= 0; i--) {
      if (!held(words[i])) continue;
      final next = i + 1 < words.length ? result[i + 1] : null;
      result[i] = next ?? words[i].end;
    }
    return result;
  }
}

class _LyricWordWidget extends StatelessWidget {
  final RichLyricWord word;
  final Duration position;
  final Color activeColor;
  final double lineOpacity;
  final double focus;
  final String wordSuffix;
  final TextStyle textStyle;

  /// End of this word's held run; null when it is not a held word.
  final Duration? sustainUntil;

  const _LyricWordWidget({
    required this.word,
    required this.position,
    required this.activeColor,
    required this.lineOpacity,
    required this.focus,
    required this.wordSuffix,
    required this.textStyle,
    this.sustainUntil,
  });

  @override
  Widget build(BuildContext context) {
    final durationUs = word.duration.inMicroseconds.toDouble();

    double progress = 0.0;
    if (durationUs > 0) {
      final elapsedUs = (position - word.start).inMicroseconds.toDouble();
      progress = (elapsedUs / durationUs).clamp(0.0, 1.0);
    } else {
      progress = position >= word.start ? 1.0 : 0.0;
    }

    final displayText = '${word.text}$wordSuffix';
    final double fontSize = textStyle.fontSize ?? PlayerTokens.lyricsFontSize;

    // Unsung words in the focused line rest at a fixed dim level; the sung
    // layer is drawn at full strength rather than faded in with the line, so
    // the wipe reads as light travelling across the text, not a fade.
    final Widget base = Text(
      displayText,
      style: textStyle.copyWith(
        color: lyricsDimInk(activeColor).withValues(
          alpha:
              lerpDouble(lineOpacity, PlayerTokens.lyricsUnsungOpacity, focus),
        ),
        shadows: null,
      ),
    );
    if (focus <= 0.0 || progress <= 0.0) return base;

    final holdUntil = sustainUntil;
    if (holdUntil != null) {
      return _buildSustained(progress, fontSize, holdUntil);
    }

    Widget lit = Text(
      displayText,
      style: textStyle.copyWith(
        color: lyricsLitInk(activeColor).withValues(alpha: focus),
        shadows: [
          Shadow(
            color: activeColor.withValues(alpha: 0.3 * focus),
            blurRadius: PlayerTokens.lyricsWordGlowBlur * 0.7,
          ),
        ],
      ),
    );

    if (progress < 1.0) {
      // The soft edge has a fixed pixel width and sweeps at a constant speed
      // from fully off the word to fully past it, so a long word shows a real
      // wipe instead of a whole-word fade. Only the word being sung pays for
      // the mask.
      lit = _wipe(
        progress: progress,
        feather: fontSize * PlayerTokens.lyricsWipeFeatherEm,
        pad: PlayerTokens.lyricsWordGlowBlur * PlayerTokens.lyricsGlowMaskPad,
        colors: const [
          Color(0xFFFFFFFF),
          Color(0xD6FFFFFF),
          Color(0x80FFFFFF),
          Color(0x29FFFFFF),
          Color(0x00FFFFFF),
        ],
        stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
        child: lit,
      );
    }

    // Slow, eased float that holds until the line hands off (focus then eases
    // it back). Its length is independent of the word's, so quick words rise
    // as gently as held ones instead of stepping up.
    final double floatUs = math
        .max(
          PlayerTokens.dLyricsWordFloat.inMicroseconds,
          word.duration.inMicroseconds,
        )
        .toDouble();
    final double floatT =
        ((position - word.start).inMicroseconds / floatUs).clamp(0.0, 1.0);
    final double lift = -fontSize *
        PlayerTokens.lyricsWordWobbleShiftEm *
        Curves.easeOutCubic.transform(floatT) *
        focus;

    return Transform.translate(
      offset: Offset(0, lift),
      // A finished wipe on a fully focused line covers the resting glyphs
      // exactly, so the dim copy underneath stops earning its second text draw
      // per word on every frame.
      child: _litCoversBase(focus, progress) ? lit : _layered(base, lit),
    );
  }

  static bool _litCoversBase(double focus, double progress) =>
      focus >= 0.999 && progress >= 1.0;

  /// Lit ink over resting ink. Unclipped, so glow and lifted glyphs are not cut
  /// off at the word's box.
  static Widget _layered(Widget base, Widget lit) =>
      Stack(clipBehavior: Clip.none, children: [base, lit]);

  /// A left-to-right wipe over [child], for use inside [_layered].
  ///
  /// A ShaderMask leaves everything outside its own box unmasked, so glow and
  /// lifted glyphs past the word's edges lit up ahead of the wipe and ended in
  /// a hard seam. The mask is grown by [pad] on every side to cover them.
  static Widget _wipe({
    required double progress,
    required double feather,
    required double pad,
    required List<Color> colors,
    required List<double> stops,
    required Widget child,
  }) {
    return Positioned(
      left: -pad,
      top: -pad,
      right: -pad,
      bottom: -pad,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) {
          final width = bounds.width - pad * 2;
          final tail =
              bounds.left + pad + progress * (width + feather) - feather;
          return ui.Gradient.linear(
            Offset(tail, 0),
            Offset(tail + feather, 0),
            colors,
            stops,
          );
        },
        child: Padding(padding: EdgeInsets.all(pad), child: child),
      ),
    );
  }

  /// Apple-style held word: letters light one after another, each swelling,
  /// rising and blooming as the note carries, then the whole word settles
  /// back together once the note is released.
  Widget _buildSustained(
    double progress,
    double fontSize,
    Duration holdUntil,
  ) {
    final chars = word.text.characters.toList();
    final n = chars.length;
    const spread = PlayerTokens.lyricsSustainSpread;

    final sinceEndUs = (position - holdUntil).inMicroseconds;
    final releaseT = sinceEndUs <= 0
        ? 0.0
        : (sinceEndUs / PlayerTokens.dLyricsSustainRelease.inMicroseconds)
            .clamp(0.0, 1.0);
    final envelope = (1 - Curves.easeInOutCubic.transform(releaseT)) * focus;

    final dim = lyricsDimInk(activeColor).withValues(
      alpha: lerpDouble(lineOpacity, PlayerTokens.lyricsUnsungOpacity, focus),
    );
    final litInk = lyricsLitInk(activeColor).withValues(alpha: focus);
    final glowInk = Color.lerp(activeColor, Colors.white, 0.55)!;

    // The motion wave is several letters wide and shaped with smoothstep, so
    // neighbouring letters travel together as one swell instead of each
    // popping on its own. Colour is not per letter at all: a single feathered
    // wipe runs across the whole word on top.
    final waveWidth = math.max(spread, n * 0.45);
    final front = progress * (n + waveWidth);
    double swellAt(int i) {
      final t = ((front - i) / waveWidth).clamp(0.0, 1.0);
      return t * t * t * (t * (t * 6 - 15) + 10) * envelope;
    }

    // [glow] draws only the halo, in transparent ink, so the lit letters can
    // sit on top of all of it instead of each halo hazing its neighbour. The
    // blur radius is fixed and only its alpha follows the swell: a radius that
    // changes every frame shimmers and cannot reuse its blur.
    Widget row(Color color, {bool glow = false}) {
      final children = <Widget>[];
      for (var i = 0; i < n; i++) {
        final swell = swellAt(i);
        final scale = 1 + PlayerTokens.lyricsSustainScale * swell;
        children.add(
          Transform(
            alignment: Alignment.bottomCenter,
            transform: Matrix4.translationValues(
              0,
              -fontSize * PlayerTokens.lyricsSustainLiftEm * swell,
              0,
            )..scaleByDouble(scale, scale, 1, 1),
            child: Text(
              chars[i],
              style: textStyle.copyWith(
                color: glow ? Colors.transparent : color,
                // Empty, not null: null inherits the line's own shadow and the
                // halo row would draw that glow a second time.
                shadows: !glow
                    ? null
                    : swell <= 0.01
                        ? const <Shadow>[]
                        : [
                            Shadow(
                              color: glowInk.withValues(alpha: 0.7 * swell),
                              blurRadius: PlayerTokens.lyricsSustainGlowBlur,
                            ),
                          ],
              ),
            ),
          ),
        );
      }
      if (wordSuffix.isNotEmpty) {
        children.add(Text(
          wordSuffix,
          style: textStyle.copyWith(
            color: glow ? Colors.transparent : color,
            shadows: glow ? const <Shadow>[] : null,
          ),
        ));
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: children,
      );
    }

    // The halo is skipped outright once the swell has settled.
    final lit = envelope <= 0.01
        ? row(litInk)
        : _layered(row(litInk, glow: true), row(litInk));
    if (_litCoversBase(focus, progress)) return lit;

    final base = row(dim);
    if (progress >= 1.0) return _layered(base, lit);

    // Wider than the normal wipe so the lit front reads as light spilling
    // across the held note rather than a hard edge stepping between letters.
    return _layered(
      base,
      _wipe(
        progress: progress,
        feather: fontSize * PlayerTokens.lyricsWipeFeatherEm * 2.4,
        pad: PlayerTokens.lyricsSustainGlowBlur *
                PlayerTokens.lyricsGlowMaskPad +
            fontSize *
                PlayerTokens.lyricsSustainLiftEm *
                (1 + PlayerTokens.lyricsSustainScale),
        colors: const [
          Color(0xFFFFFFFF),
          Color(0xC0FFFFFF),
          Color(0x70FFFFFF),
          Color(0x24FFFFFF),
          Color(0x00FFFFFF),
        ],
        stops: const [0.0, 0.3, 0.55, 0.8, 1.0],
        child: lit,
      ),
    );
  }
}
