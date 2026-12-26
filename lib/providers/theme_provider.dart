import 'dart:ui' show Color;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../presentation/tokens/app_tokens.dart';
import '../services/color_extraction_service.dart';

/// The palette of the playing cover. It reaches the screen only through
/// [playingAccentProvider]; every other colour of the app is fixed.
class ThemeState {
  final ExtractedPalette? extractedPalette;

  /// The song [extractedPalette] belongs to. Extraction is asynchronous, so
  /// results can land after the user has skipped on; this is what lets a stale
  /// one be discarded instead of tinting the app with a previous track's cover.
  final String? paletteFilename;

  ThemeState({
    this.extractedPalette,
    this.paletteFilename,
  });

  ThemeState withPalette(ExtractedPalette? palette, String? filename) {
    return ThemeState(
      extractedPalette: palette,
      paletteFilename: filename,
    );
  }
}

class ThemeNotifier extends Notifier<ThemeState> {
  @override
  ThemeState build() => ThemeState();

  /// Applies the palette extracted for [forFilename].
  ///
  /// A null [palette] clears the accent rather than leaving the previous song's
  /// colour in place — a cover that fails to decode should fall back to the
  /// default theme, not borrow another album's hue.
  void updateExtractedPalette(
    ExtractedPalette? palette, {
    required String forFilename,
  }) {
    if (state.extractedPalette == palette &&
        state.paletteFilename == forFilename) {
      return;
    }
    state = state.withPalette(palette, forFilename);
  }
}

final themeProvider =
    NotifierProvider<ThemeNotifier, ThemeState>(ThemeNotifier.new);

/// Colour of everything that shows the playing song: its progress, its
/// visualizer and the active player controls. Taken from its cover.
///
/// A black-and-white cover has no hue to give, so it gets cream. Blush is only
/// for a song without a readable cover.
final playingAccentProvider = Provider<Color>((ref) {
  final palette = ref.watch(themeProvider.select((s) => s.extractedPalette));
  if (palette == null) return AppTokens.blush;
  return palette.isNeutral ? AppTokens.fgPrimary : palette.color;
});
