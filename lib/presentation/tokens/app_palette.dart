import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Every surface colour in the app, derived from one cover accent.
///
/// It travels as a [ThemeExtension], so a page that rides its own artwork (an
/// artist, an album, the player) retints everything below it just by applying
/// `AppTheme.forAccent`. Widgets read `context.palette` and never mix a surface
/// colour of their own.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  /// The page itself: near-black, in the cover's hue.
  final Color page;

  /// Where a page starts at the top of the screen before easing into [page].
  final Color pageTop;

  /// The one saturated block on a screen, such as the mini player.
  final Color panel;

  /// Fill for sheets, dialogs and menus.
  final Color sheet;

  /// Off-white used for text on solid blocks and for solid controls.
  final Color ink;

  /// Reads on top of [ink].
  final Color onInk;

  final Color accent;

  const AppPalette({
    required this.page,
    required this.pageTop,
    required this.panel,
    required this.sheet,
    required this.ink,
    required this.onInk,
    required this.accent,
  });

  factory AppPalette.fromAccent(Color accent, {bool neutral = false}) {
    final HSLColor hsl = HSLColor.fromColor(accent);
    final double s = neutral ? 0 : hsl.saturation;
    Color tone(double saturation, double lightness) => HSLColor.fromAHSL(
          1,
          hsl.hue,
          math.min(s, saturation),
          lightness,
        ).toColor();
    final Color page = tone(0.23, 0.086);
    return AppPalette(
      page: page,
      pageTop: tone(0.30, 0.235),
      panel: tone(0.32, 0.345),
      sheet: tone(0.24, 0.165),
      ink: tone(0.40, 0.96),
      onInk: page,
      accent: accent,
    );
  }

  static AppPalette of(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.extension<AppPalette>() ??
        AppPalette.fromAccent(theme.colorScheme.primary);
  }

  // ThemeData compares its extensions. Without value equality every rebuild
  // looks like a new theme and restyles the whole tree below it.
  @override
  bool operator ==(Object other) =>
      other is AppPalette &&
      other.page == page &&
      other.pageTop == pageTop &&
      other.panel == panel &&
      other.sheet == sheet &&
      other.ink == ink &&
      other.onInk == onInk &&
      other.accent == accent;

  @override
  int get hashCode =>
      Object.hash(page, pageTop, panel, sheet, ink, onInk, accent);

  @override
  AppPalette copyWith({
    Color? page,
    Color? pageTop,
    Color? panel,
    Color? sheet,
    Color? ink,
    Color? onInk,
    Color? accent,
  }) =>
      AppPalette(
        page: page ?? this.page,
        pageTop: pageTop ?? this.pageTop,
        panel: panel ?? this.panel,
        sheet: sheet ?? this.sheet,
        ink: ink ?? this.ink,
        onInk: onInk ?? this.onInk,
        accent: accent ?? this.accent,
      );

  @override
  AppPalette lerp(covariant AppPalette? other, double t) {
    if (other == null) return this;
    return AppPalette(
      page: Color.lerp(page, other.page, t)!,
      pageTop: Color.lerp(pageTop, other.pageTop, t)!,
      panel: Color.lerp(panel, other.panel, t)!,
      sheet: Color.lerp(sheet, other.sheet, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      onInk: Color.lerp(onInk, other.onInk, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
    );
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get palette => AppPalette.of(this);
}
