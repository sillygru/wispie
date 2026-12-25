import 'package:flutter/material.dart';

import 'player_tokens.dart';

/// Every surface colour in the app: icon black, cream and a little blush.
///
/// It travels as a [ThemeExtension]. Widgets read `context.palette` and never
/// mix a surface colour of their own.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  /// The page itself: the black of the app icon.
  final Color page;

  /// Cards, the bottom bar and the row that is playing.
  final Color panel;

  /// Fill for sheets, dialogs and menus.
  final Color sheet;

  /// Tiles and circles that sit on a [panel] or [sheet].
  final Color tile;

  /// Cream, for text and for solid controls.
  final Color ink;

  /// Reads on top of [ink].
  final Color onInk;

  /// Blush. Only for hearts, what is playing, progress and the busiest bar.
  final Color accent;

  const AppPalette({
    required this.page,
    required this.panel,
    required this.sheet,
    required this.tile,
    required this.ink,
    required this.onInk,
    required this.accent,
  });

  static const AppPalette brand = AppPalette(
    page: PlayerTokens.black,
    panel: PlayerTokens.panel,
    sheet: PlayerTokens.panel,
    tile: PlayerTokens.tile,
    ink: PlayerTokens.cream,
    onInk: PlayerTokens.black,
    accent: PlayerTokens.blush,
  );

  static AppPalette of(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ?? brand;

  // ThemeData compares its extensions. Without value equality every rebuild
  // looks like a new theme and restyles the whole tree below it.
  @override
  bool operator ==(Object other) =>
      other is AppPalette &&
      other.page == page &&
      other.panel == panel &&
      other.sheet == sheet &&
      other.tile == tile &&
      other.ink == ink &&
      other.onInk == onInk &&
      other.accent == accent;

  @override
  int get hashCode => Object.hash(page, panel, sheet, tile, ink, onInk, accent);

  @override
  AppPalette copyWith({
    Color? page,
    Color? panel,
    Color? sheet,
    Color? tile,
    Color? ink,
    Color? onInk,
    Color? accent,
  }) =>
      AppPalette(
        page: page ?? this.page,
        panel: panel ?? this.panel,
        sheet: sheet ?? this.sheet,
        tile: tile ?? this.tile,
        ink: ink ?? this.ink,
        onInk: onInk ?? this.onInk,
        accent: accent ?? this.accent,
      );

  @override
  AppPalette lerp(covariant AppPalette? other, double t) {
    if (other == null) return this;
    return AppPalette(
      page: Color.lerp(page, other.page, t)!,
      panel: Color.lerp(panel, other.panel, t)!,
      sheet: Color.lerp(sheet, other.sheet, t)!,
      tile: Color.lerp(tile, other.tile, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      onInk: Color.lerp(onInk, other.onInk, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
    );
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get palette => AppPalette.of(this);
}
