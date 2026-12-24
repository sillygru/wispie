import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/theme_provider.dart';
import '../motion/motion_tokens.dart';
import '../widgets/collection_accent_scope.dart';

/// Shared design tokens for the unified player screen.
///
/// Every pane (Lyrics / Player / Queue) imports this and hardcodes nothing.
/// The three panes read as one app because they draw from one set of values —
/// if a pane starts inventing its own spacing, radii or type, they drift apart
/// again, which is exactly what this file exists to prevent.
class PlayerTokens {
  const PlayerTokens._();

  /// The bundled house typeface. Styles that replace the inherited one, as
  /// button and app bar themes do, have to name it themselves.
  static const String fontFamily = 'Archivo';

  // Spacing scale
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 24;
  static const double s6 = 32;

  /// Side margin of page content.
  static const double gutter = 18;

  // Corner radii
  static const double rSm = 7;
  static const double rMd = 14;
  static const double rLg = 20;
  static const double rSheetFlight = 24;

  static const double barCoverHandoff = 0.024;
  static const double panelCoverHandoff = 0.08;
  static const double coverPullWidth = 0.05;
  static const double coverPullHeight = 0.11;
  static const double coverPullLead = 0.045;
  static const double coverPullCorners = 0.34;
  static const Duration dCoverVelocityFilter = Duration(milliseconds: 18);
  static const BoxShadow playerCoverShadow = BoxShadow(
    color: Color(0x73000000),
    blurRadius: 34,
    offset: Offset(0, 14),
  );

  static const double rPill = 999;

  static BorderRadius get brSm => BorderRadius.circular(rSm);
  static BorderRadius get brMd => BorderRadius.circular(rMd);
  static BorderRadius get brLg => BorderRadius.circular(rLg);
  static BorderRadius get brPill => BorderRadius.circular(rPill);

  // Motion — named rungs from the shared engine, so the player and the rest
  // of the app cannot drift apart.
  static const Duration dFast = MotionTokens.fast;
  static const Duration dBase = MotionTokens.base;
  static const Duration dSlow = MotionTokens.slow;
  static const Duration dLyricsLine = Duration(milliseconds: 520);
  static const Duration dLyricsLineRipple = Duration(milliseconds: 55);
  static const Duration dLyricsScroll = Duration(milliseconds: 650);
  static const Duration dLyricsCascade = Duration(milliseconds: 620);
  static const Duration dLyricsCascadeStagger = Duration(milliseconds: 38);
  static const int lyricsCascadeMaxSteps = 8;
  static const Duration dLyricsLoaderTransition = Duration(milliseconds: 600);
  static const Duration dLyricsInstrumentalFill = Duration(milliseconds: 150);
  static const Duration dLyricsInstrumentalOscillation =
      Duration(milliseconds: 1250);
  static const Duration dLyricsResumeSlideIn = Duration(milliseconds: 200);
  static const Duration dLyricsResumeSlideOut = Duration(milliseconds: 150);
  static const Duration dLyricsResumeOpacityIn = Duration(milliseconds: 150);
  static const Duration dLyricsResumeOpacityOut = Duration(milliseconds: 100);

  static const Duration dLyricsWordFloat = Duration(milliseconds: 1000);
  static const double lyricsUnsungOpacity = 0.4;
  static const double lyricsWipeFeatherEm = 0.55;
  static const double lyricsWordWobbleShiftEm = 0.05;
  static const double lyricsWordGlowBlur = 14;

  /// Words held at least this long get the per-letter sustain treatment.
  static const Duration dLyricsSustainThreshold = Duration(milliseconds: 1000);

  /// A held word must also outlast the line's median word by this factor, so a
  /// slow song does not swell every word.
  static const double lyricsSustainRelativeRatio = 1.8;
  static const Duration dLyricsSustainRelease = Duration(milliseconds: 650);
  static const double lyricsSustainScale = 0.07;
  static const double lyricsSustainLiftEm = 0.09;
  static const double lyricsSustainGlowBlur = 22;

  /// Wipe masks extend this many blur radii past the word, which covers all
  /// of a glow's visible falloff.
  static const double lyricsGlowMaskPad = 1.5;

  /// Letters lit at once across a sustained word; higher is a softer front.
  static const double lyricsSustainSpread = 2.2;
  static const double lyricsScrollPosRatio = 0.37;
  static const double lyricsActiveOpacity = 1.0;
  static const double lyricsInactiveOpacity = 0.30;
  static const double lyricsPlayedOpacity = 0.60;

  /// Opacity lost per line of distance from the active line, floored at
  /// [lyricsMinOpacity], so focus falls off with depth instead of in one step.
  static const double lyricsDistanceFalloff = 0.07;
  static const double lyricsMinOpacity = 0.14;

  static const Curve cStandard = MotionTokens.standardCurve;
  static const Curve cEmphasized = MotionTokens.emphasized;
  static const Curve cLyricsScroll = Cubic(0.86, 0.0, 0.2, 1.0);
  static const Curve cLyricsCascade = Cubic(0.3, 0.9, 0.25, 1.0);
  static const Curve cLyricsLoader = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve cLyricsResumeSlide = Cubic(0.5, 1.0, 0.89, 1.0);
  static const Curve cLyricsLine = Cubic(0.22, 1.0, 0.36, 1.0);

  /// Overshoot-and-settle, for small glyphs and badges that should feel sprung.
  static const Curve cSpring = MotionTokens.popCurve;

  /// Material 3 emphasized decelerate: quick launch, long soft landing.
  static const Curve cEmphasizedDecel = MotionTokens.emphasizedDecel;
  static const Curve cEmphasizedAccel = MotionTokens.emphasizedAccel;

  /// Maximum rubber-band travel on either side of the panel's seats.
  static const double panelRubberRoom = 0.05;
  static const double panelActuation = 100;
  static const double panelFlingVelocity = 500;

  static const Curve cPanelWiden = Curves.easeOutCubic;
  static const double panelShellHandoff = 0.18;

  /// The phone player starts as a copy of the bar, so it takes over sooner.
  static const double panelMorphHandoff = 0.06;

  /// Re-catch windows, timed from the start of a close: anywhere in the zone,
  /// then a band around the lift point, and a flat window for touchpad/mouse.
  static const Duration panelCloseGrace = Duration(milliseconds: 380);
  static const Duration panelCloseLinger = Duration(milliseconds: 250);
  static const double panelGraceBand = 72;
  static const Duration panelCloseGraceIndirect = Duration(milliseconds: 1200);

  /// Cursor travel that disarms the touchpad re-open.
  static const double panelGraceHoverSlop = 24;

  /// Opening is critically damped; closing keeps a small dip into the dock.
  static final SpringDescription panelOpenSpring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: 1);
  static final SpringDescription panelCloseSpring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: 0.8);

  /// Share of the screen height, measured from the bottom, where the grace
  /// window listens. An upward swipe starts where the thumb ended the close, so
  /// the window has to reach well past the dock.
  static const double panelGraceZone = 0.65;

  /// How far the dock sinks per unit of rebound compression.
  static const double dockDip = 115;

  /// Artwork slot inside the dock bar and the collapsed ball, so the cover
  /// flight can start on exactly the pixels the bar draws.
  static const double dockArtInset = 9;
  static const double dockArtSize = 46;
  static const double dockBallInset = 4;
  static const double dockBarHeight = 64;
  static const Duration dTrackSwitch = MotionTokens.long;
  static const Duration dTrackSwitchTimeout = Duration(milliseconds: 700);

  /// How long a removed queue entry can be taken back.
  static const Duration dQueueUndo = Duration(seconds: 4);

  static const Curve cTrackSwitch = MotionTokens.exitCurve;

  static const double scrollbarThicknessIdle = 5;
  static const double scrollbarThickness = 7;
  static const double scrollbarHeldThickness = 10;
  static const double scrollbarHitRadius = 15;
  static const double scrollbarHitVisibility = 0.2;
  static const double scrollbarInset = 4;
  static const double scrollbarTrackInset = 8;
  static const double scrollbarMinLength = 40;
  static const double scrollbarMaxAlpha = 0.75;
  static const double scrollbarEdgeTolerance = 6;
  static const double scrollbarPullResistance = 42;
  static const double scrollbarMaxContraction = 0.62;
  static const Duration dScrollbarRelease = MotionTokens.medium;
  static const Duration dScrollbarFadeIn = MotionTokens.fast;
  static const Duration dScrollbarFadeOut = MotionTokens.medium;
  static const Duration dScrollbarIdle = Duration(milliseconds: 1500);

  /// Song rows in the library and in search results.
  static const double rowHeightTall = 66;

  // Glass recipe — one fill, used by every raised surface.
  // Previously a BackdropFilter blur on top; removed because the backdrop
  // behind these surfaces is already a pre-blurred image, so the live blur
  // paid a saveLayer for no visible frost. The fill carries the material.
  static const double glassFillAlpha = 0.20;
  static const double glassFillAlphaStrong = 0.32;

  // Shared opacity ladder for foreground text and icons
  static const double aPrimary = 1.0;
  static const double aSecondary = 0.66;
  static const double aTertiary = 0.5;
  static const double aPlayed = 0.42;

  /// Tint for an accent-filled surface that has to stay a background — the
  /// timing pill, nudge keys, selection chips. Higher than the 0.12 the sheets
  /// use for the same idea, because these sit over the blurred cover rather
  /// than over a flat sheet fill, where 0.12 disappears into the artwork.
  static const double accentWash = 0.14;
  static const double lyricsTimingControlHeight = 48;

  // Layout
  static const double coverMaxFraction = 0.72;
  static const double rowHeight = 64;
  static const double artSize = 48;
  static const double lyricsFontSize = 32;

  /// Wide panes grow the type toward [lyricsFontSizeMax] so fewer, larger
  /// lines fill the view.
  static const double lyricsFontSizeMax = 46;
  static const double lyricsFontWidthRatio = 0.088;
  static const double lyricsFontSizeCompact = 20;
  static const double lyricsTranslationScale = 0.68;
  static const double lyricsActiveScale = 1.0;
  static const double lyricsInactiveScale = 0.93;

  // Transport dock. The compact rung is used below
  // WideLayout.compactBreakpoint so the control row breathes in a narrow
  // portrait window instead of spanning edge to edge.
  static const double playControlSize = 72;
  static const double playControlSizeCompact = 64;
  static const double skipIconSize = 38;
  static const double skipIconSizeCompact = 34;

  /// The accent colour for the whole screen: the palette extracted from the
  /// current cover, falling back to the theme primary.
  ///
  /// [AudioPlayerManager] already pushes extracted palettes into [themeProvider]
  /// as tracks change, so this stays in sync on its own.
  ///
  /// A [CollectionAccentScope] further up the tree wins — that is how an artist
  /// or album page tints itself from its own cover instead of the track that
  /// happens to be playing.
  ///
  /// Used exactly as extracted. The native palette processor already lifts it
  /// into a legible band; correcting it again would make screens disagree.
  static Color accentOf(BuildContext context, WidgetRef ref) {
    final scoped = CollectionAccentScope.maybeOf(context)?.accent;
    if (scoped != null) return scoped;
    final extracted = ref.watch(themeProvider).extractedColor;
    return extracted ?? Theme.of(context).colorScheme.primary;
  }

  /// Foreground that reads on top of [background] — used for the icon inside
  /// the filled play button, where a fixed black would vanish on dark accents.
  static Color onAccent(Color background) {
    return background.computeLuminance() > 0.45
        ? const Color(0xFF0B0B0B)
        : Colors.white;
  }

  // Type ramp — derived from the app text theme so the house style carries into
  // the player. The ramp tops out at w700: the app's icon set is a hairline
  // stroke, and type heavier than that made the glyphs beside it look unfinished.
  // Tracking stays gentle for the same reason — the icons are open and airy, so
  // tightly-tracked headings read as a different design system.
  static TextStyle paneTitle(BuildContext context) =>
      (Theme.of(context).textTheme.titleLarge ?? const TextStyle()).copyWith(
        fontWeight: FontWeight.w700,
        fontSize: 21,
        letterSpacing: -0.2,
        color: Colors.white,
      );

  /// The playing song's name on the player page.
  static TextStyle nowPlayingTitle(BuildContext context) =>
      paneTitle(context).copyWith(fontSize: 31, height: 1.08);

  static TextStyle trackTitle(BuildContext context) => const TextStyle(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w600,
        fontSize: 16.5,
        letterSpacing: -0.1,
        color: Colors.white,
      );

  static TextStyle trackSubtitle(BuildContext context) => TextStyle(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w500,
        fontSize: 14,
        letterSpacing: 0,
        color: Colors.white.withValues(alpha: aSecondary),
      );

  static TextStyle meta(BuildContext context) => TextStyle(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w500,
        fontSize: 13,
        letterSpacing: 0.1,
        color: Colors.white.withValues(alpha: aTertiary),
      );

  /// Quiet label above a group of rows. Sentence case, like all other text.
  static TextStyle sectionLabel(BuildContext context) => TextStyle(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w600,
        fontSize: 14.5,
        color: Colors.white.withValues(alpha: aSecondary),
      );
}
