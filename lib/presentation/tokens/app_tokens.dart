import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../motion/motion_springs.dart';
import 'player_tokens.dart';

/// The z-layer a surface lives on. Drives both its fill and its shadow through
/// [AppTokens.fillFor] / [AppTokens.shadowFor], so the whole app shares one
/// sense of depth. See the "depth ladder" section in [AppTokens].
enum AppDepth { well, raised, floating }

/// Design tokens for everything *outside* the unified player.
///
/// The player already runs on [PlayerTokens]; this file deliberately aliases
/// those values rather than re-declaring them, so the two halves of the app
/// cannot drift apart. If a number needs to change, it changes in one place.
///
/// Where the player earns its depth from blurred glass over cover art, the app
/// builds depth from a layered ladder instead (see "depth ladder" below): a
/// raised surface is a lighter fill lifted by a soft shadow, a recessed well
/// is a darker fill sunk into the canvas — never an outline, never glass.
class AppTokens {
  const AppTokens._();

  // ---------------------------------------------------------------- spacing
  static const double s1 = PlayerTokens.s1; // 4
  static const double s2 = PlayerTokens.s2; // 8
  static const double s3 = PlayerTokens.s3; // 12
  static const double s4 = PlayerTokens.s4; // 16
  static const double s5 = PlayerTokens.s5; // 24
  static const double s6 = PlayerTokens.s6; // 32

  /// Side margin of page content. Full-width rows, headers, grids and the
  /// dock all start here.
  static const double gutter = PlayerTokens.gutter;

  static const String fontFamily = PlayerTokens.fontFamily;

  // ----------------------------------------------------------------- radii
  static const double rSm = PlayerTokens.rSm; // 14
  static const double rMd = PlayerTokens.rMd; // 20
  static const double rLg = PlayerTokens.rLg; // 28
  static const double rPanel = PlayerTokens.rPanel; // 30
  static const double rSheet = PlayerTokens.rSheet; // 34
  static const double rPill = PlayerTokens.rPill;

  static BorderRadius get brSm => PlayerTokens.brSm;
  static BorderRadius get brMd => PlayerTokens.brMd;
  static BorderRadius get brLg => PlayerTokens.brLg;
  static BorderRadius get brPill => PlayerTokens.brPill;

  // ---------------------------------------------------------------- motion
  static const Duration dFast = PlayerTokens.dFast; // 180ms
  static const Duration dBase = PlayerTokens.dBase; // 260ms
  static const Duration dSlow = PlayerTokens.dSlow; // 420ms
  static const Curve cStandard = PlayerTokens.cStandard;
  static const Curve cEmphasized = PlayerTokens.cEmphasized;
  static const Curve cSpring = PlayerTokens.cSpring;
  static const Curve cEmphasizedDecel = PlayerTokens.cEmphasizedDecel;
  static const Curve cEmphasizedAccel = PlayerTokens.cEmphasizedAccel;

  // ----------------------------------------------------------------- springs
  // The one thing the app was missing next to the player: a shared physical
  // feel for touch. A spring is defined by mass/stiffness/damping and, unlike a
  // curve, it is *interruptible* — re-run it from the element's current value
  // and velocity and it retargets smoothly instead of snapping back to 0. That
  // is the "hold your finger mid-animation" feel; every [Pressable] uses these.

  /// Standard press response — quick, barely any overshoot. Buttons, rows,
  /// nav items: the surface dips under the finger and settles back crisply.
  static const SpringDescription springSnappy = MotionSprings.snappy;

  /// A touch looser, with a hint of overshoot — for larger moving surfaces
  /// (cards, sheets) where a little bounce reads as physical rather than nervous.
  static const SpringDescription springGentle = MotionSprings.gentle;

  /// How far a [Pressable] scales down while held. Small on purpose — iOS press
  /// feedback is felt more than seen.
  static const double pressScale = 0.96;

  // --------------------------------------------------------- tonal surfaces
  /// A cool wash that turns the page into the panel colour, and a panel into
  /// the tile colour, so the same fill works on both.
  static const Color _lift = Color(0xFFC0CEE9);
  static const double surface1Alpha = 0.077;
  static const double surface2Alpha = 0.15;

  /// The active/now-playing row. Accent-tinted wash, never a border.
  static const double accentWashAlpha = 0.12;

  /// Fill for a raised surface at [level] (1 or 2).
  static Color surface(int level) =>
      _lift.withValues(alpha: level >= 2 ? surface2Alpha : surface1Alpha);

  /// Style for a secondary button, beside the cream [FilledButton].
  static ButtonStyle get tonalButton => FilledButton.styleFrom(
        backgroundColor: surface(2),
        foregroundColor: fgPrimary,
      );

  // ------------------------------------------------------------ icon language
  // Stroke weight pairs the glyphs with w600 text; the heavier rung is for
  // selected ones.
  static const double iconStroke = 2.3;
  static const double iconStrokeEmphasis = 2.6;

  /// Icon sizes. Three rungs, replacing the ad-hoc 15/18/20/24/26 that used to
  /// be chosen per call site.
  static const double iconSm = 18; // inline, trailing chevrons, chips
  static const double iconMd = 22; // rows, buttons, nav — the default
  static const double iconLg = 26; // headers, empty states

  // --------------------------------------------------------- depth ladder
  // Depth is only ever a flat change of tone: panels are lighter than the page
  // and fields darker. Nothing casts a shadow or carries an outline.

  /// A recessed well is *darker* than the canvas — a black wash, not a white
  /// one — so it reads as sunk in rather than lifted.
  static const double wellAlpha = 0.3;
  static Color get wellFill => Colors.black.withValues(alpha: wellAlpha);

  static Color get floatingFill => surface(1);

  // ------------------------------------------------------- foreground ladder
  static const double aPrimary = PlayerTokens.aPrimary; // 1.0
  static const double aSecondary = PlayerTokens.aSecondary; // 0.62
  static const double aTertiary = PlayerTokens.aTertiary; // 0.42

  static Color fg([double alpha = aPrimary]) =>
      PlayerTokens.cream.withValues(alpha: alpha);

  // Const equivalents of the three rungs, for `const` widget trees where a
  // method call is not allowed.
  static const Color fgPrimary = PlayerTokens.cream;
  static const Color fgSecondary = PlayerTokens.creamSecondary;
  static const Color fgTertiary = PlayerTokens.creamTertiary;
  static const Color black = PlayerTokens.black;

  /// Hearts in lists and small marks. What belongs to the playing song takes
  /// `playingAccentProvider` instead.
  static const Color blush = PlayerTokens.blush;

  // ------------------------------------------------------------- semantics
  // Named roles instead of Colors.red / Colors.orange / Colors.green literals,
  // pitched to sit on a dark background without shouting.
  static const Color danger = Color(0xFFE8806F);
  static const Color warning = Color(0xFFE5B26E);
  static const Color success = Color(0xFF8DBF9B);
  static const Color info = Color(0xFF9DB6CE);

  // ----------------------------------------------------------------- accent
  /// Colour of active controls, the same as in the player.
  static Color accentOf(BuildContext context, WidgetRef ref) =>
      PlayerTokens.accentOf(context, ref);

  /// Foreground that reads on top of [background] — for filled accent chips
  /// and buttons, where a fixed black would vanish on a dark accent.
  static Color onAccent(Color background) => PlayerTokens.onAccent(background);

  // -------------------------------------------------------------- type ramp
  /// Large screen title, used once per screen.
  ///
  /// The whole ramp is pitched one step lighter than it once was, and tracking
  /// is much less negative. Near-black type at tight tracking sat beside a
  /// hairline icon like two different products; w700 is the heaviest rung the
  /// icon set can hold its own against.
  static TextStyle screenTitle(BuildContext context) => const TextStyle(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w700,
        fontSize: 29,
        height: 1.1,
        letterSpacing: -0.4,
        color: PlayerTokens.cream,
      );

  /// Title inside a sheet, dialog or pushed sub-screen.
  static TextStyle paneTitle(BuildContext context) =>
      PlayerTokens.paneTitle(context);

  /// Quiet label above a block of rows.
  static TextStyle sectionLabel(BuildContext context) =>
      PlayerTokens.sectionLabel(context);

  /// Primary line of a list row.
  static TextStyle rowTitle(BuildContext context) =>
      PlayerTokens.trackTitle(context);

  /// Secondary line of a list row.
  static TextStyle rowSubtitle(BuildContext context) =>
      PlayerTokens.trackSubtitle(context);

  /// Counts, durations, timestamps — the quietest text in the system.
  static TextStyle meta(BuildContext context) => PlayerTokens.meta(context);

  /// The number in a stat tile.
  static TextStyle stat(BuildContext context) => const TextStyle(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w700,
        fontSize: 22,
        letterSpacing: -0.3,
        color: PlayerTokens.cream,
      );

  /// The one number a screen is *about* — the listening total, the streak, the
  /// length of the current queue. Sits above [stat] the way a hero figure sits
  /// above a caption, and is used exactly once per screen.
  static TextStyle display(BuildContext context) => const TextStyle(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w700,
        fontSize: 40,
        letterSpacing: -0.6,
        height: 1.05,
        color: PlayerTokens.cream,
      );

  /// Axis and tick labels under a chart.
  ///
  /// A rung below [meta] rather than a smaller copy of it: at 11px the tighter
  /// tracking and lighter weight are what keep a 24-tick axis from shouting.
  static TextStyle axisLabel(BuildContext context) => TextStyle(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w500,
        fontSize: 11,
        letterSpacing: 0.1,
        color: PlayerTokens.cream.withValues(alpha: aTertiary),
      );

  /// Geometry for the charts on the stats screen. Charts are the one place
  /// where a number is a measurement rather than a token, so they get their
  /// own named values instead of literals scattered across painters.
  static const double chartBarHeight = 8;
  static const double chartRowBarHeight = 5;
  static const double chartPlotGap = AppTokens.s1;
  static const double chartHeight = 150;
  static const double chartHeightSmall = 100;

  /// Bars that are neither the busiest nor under the finger.
  static const double chartRestAlpha = 0.3;

  /// Few bars stay bars instead of growing into blocks.
  static const double chartBarMaxWidth = 32;

  /// Title under a media card in a carousel or grid.
  static TextStyle cardTitle(BuildContext context) => const TextStyle(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w600,
        fontSize: 15,
        letterSpacing: -0.2,
        color: PlayerTokens.cream,
      );

  // The opening screen, in the sizes Android 12+ gives its own splash: a mark on
  // a square canvas, seen through the circle in its middle.
  static const Color splashBackground = PlayerTokens.black;
  static const double splashCanvas = 288;
  static const double splashWindow = 192;
  static const double splashRise = 7;
  static const double splashDrop = 170;
  static const Duration dSplashIdle = Duration(milliseconds: 1200);
  static const Duration dSplashExit = Duration(milliseconds: 750);

  // ------------------------------------------------------------ top popup
  static const double popupMaxWidth = 520;
  static const double popupMinHeight = 72;
  static const double popupTileSize = 40;
  static const double popupScrimAlpha = 0.55;

  /// How dark the page gets behind a bottom panel.
  static const double sheetScrimAlpha = 0.7;
  static const double popupTintAlpha = 0.16;
  static const double popupTileAlpha = 0.2;

  // ---------------------------------------------------------------- layout
  static const double rowHeight = PlayerTokens.rowHeight; // 64
  static const double rowHeightTall = PlayerTokens.rowHeightTall; // 66
  static const double artSizeLarge = 48;

  /// Covers of song rows.
  static const double artSizeSong = 48;

  /// Covers of rows that open a playlist or a folder.
  static const double artSizeCollection = 48;
  static const double artSizeGrid = 180;
  static const double artSize = PlayerTokens.artSize; // 48

  /// Bottom padding for scroll views so content clears the now-playing bar
  /// and the bottom dock.
  // Clears the floating dock: nav pill plus the expanded mini player above it.
  static const double scrollBottomInset = 180;

  static const double refreshTrigger = s6 * 5;
  static const double refreshRestExtent = 58;
  static const double refreshWaveWidth = s6 * 2;
  static const double refreshTrackAlpha = 0.22;
  static const double refreshOverpull = 0.4;
  static const double refreshOvershoot = 0.2;
}
