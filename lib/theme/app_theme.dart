import 'package:flutter/material.dart';
import '../providers/theme_provider.dart';
import '../presentation/tokens/app_palette.dart';
import '../presentation/tokens/app_tokens.dart';

/// The app is dark-only and always matches the current cover. There are no
/// user-facing theme modes: the artwork *is* the theme. What varies is only the
/// seed colour — pulled from the cover, or the signature pink before one loads.
///
/// Component themes are declared here in full. That is deliberate: every widget
/// theme left undeclared is a widget that gets styled at its call site instead,
/// which is how the app drifted into several visual languages in the first
/// place.
class AppTheme {
  // Signature accent used when no cover colour is driving the theme. The old
  // default was Material's stock lavender (0xFFBB86FC) — the single most
  // recognisable "untouched Flutter / generated app" tell there is. This warm
  // pink gives the app an identity of its own before a track's artwork takes
  // over, and its hue sits clear of every semantic role (danger/warning/
  // success/info) so the brand accent is never mistaken for one. (Swap the hex
  // to re-tune.)
  static const Color _defaultSeed = Color(0xFFF7B2B4);

  /// The one theme entry point. Always cover-matching:
  ///  - no artwork colour yet  → the signature pink identity
  ///  - black-and-white cover  → match its *absence* of colour (OLED variant),
  ///    rather than amplifying sensor noise into a fake hue
  ///  - otherwise              → seed from the (already legibility-corrected)
  ///    cover accent
  static ThemeData getTheme(ThemeState state) {
    final effectiveCoverColor = state.extractedColor;

    if (effectiveCoverColor == null) return _identityTheme();
    if (state.isNeutralCover) return _oledTheme();
    return _coverTheme(effectiveCoverColor);
  }

  /// The player rides the playing track's own cover, even while an artist or
  /// album page is tinting the rest of the app.
  static ThemeData getPlayerTheme(ThemeState state) {
    final palette = state.trackPalette;
    if (palette == null) return _identityTheme();
    return palette.isNeutral ? _oledTheme() : _coverTheme(palette.color);
  }

  /// No cover colour yet: the signature accent the app starts on.
  static ThemeData _identityTheme() => _identity;

  static final ThemeData _identity = _buildTheme(
    seed: _defaultSeed,
    palette: AppPalette.fromAccent(_defaultSeed),
  );

  static final ThemeData _oled = _buildTheme(
    seed: Colors.white,
    palette: AppPalette.fromAccent(Colors.white, neutral: true),
  );

  /// Themes by accent, oldest first. Seeding a colour scheme is slow enough to
  /// drop a frame, and pages ask for theirs on every build.
  static final Map<int, ThemeData> _coverThemes = {};
  static const int _maxCoverThemes = 16;

  /// Theme for a page that has its own artwork to match — an artist or album
  /// page, which follows *its* cover rather than the playing track's.
  ///
  /// Separate from [getTheme] because the neutral test has to come from the
  /// accent being applied, not from the playing track's palette: a colourless
  /// album opened over a colourful track must still go colourless.
  static ThemeData forAccent(Color accent, {required bool isNeutral}) =>
      isNeutral ? _oledTheme() : _coverTheme(accent);

  /// The one place a cover accent becomes a theme. Both the app and the player
  /// route through it, which is what keeps them on the same colour — they used
  /// to apply their own separate corrections and end up two shades apart.
  ///
  /// The accent arrives corrected for legibility by the native palette
  /// processor, so it is used directly rather than dimmed again.
  static ThemeData _coverTheme(Color accent) {
    final int key = accent.toARGB32();
    final ThemeData theme = _coverThemes.remove(key) ??
        _buildTheme(seed: accent, palette: AppPalette.fromAccent(accent));
    _coverThemes[key] = theme;
    if (_coverThemes.length > _maxCoverThemes) {
      _coverThemes.remove(_coverThemes.keys.first);
    }
    return theme;
  }

  static ThemeData _oledTheme() => _oled;

  static ThemeData _buildTheme({
    required Color seed,
    required AppPalette palette,
  }) {
    final Color background = palette.page;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
      surface: background,
    ).copyWith(
      primary: seed,
      surfaceContainerHighest: palette.sheet,
      // Backstop: any Material widget that still reaches for an outline colour
      // of its own draws nothing.
      outline: Colors.transparent,
      outlineVariant: Colors.transparent,
    );

    final onSurfaceVariant =
        Colors.white.withValues(alpha: AppTokens.aSecondary);

    return ThemeData(
      useMaterial3: true,
      fontFamily: AppTokens.fontFamily,
      extensions: [palette],
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      splashFactory: InkSparkle.splashFactory,

      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          fontSize: 32,
        ),
        headlineMedium: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          fontSize: 28,
        ),
        headlineSmall: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          fontSize: 26,
        ),
        titleLarge: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          fontSize: 20,
        ),
        titleMedium: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          fontSize: 16,
        ),
        bodyMedium: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          fontSize: 14,
        ),
        bodySmall: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.1,
          fontSize: 12,
        ),
      ),

      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 24,
          letterSpacing: -0.3,
          color: Colors.white,
        ),
      ),

      // Flat tonal, never bordered, never elevated.
      cardTheme: CardThemeData(
        color: AppTokens.surface(1),
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppTokens.brMd,
          side: BorderSide.none,
        ),
      ),

      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppTokens.s4,
          vertical: AppTokens.s1,
        ),
        shape: RoundedRectangleBorder(borderRadius: AppTokens.brMd),
        iconColor: onSurfaceVariant,
        textColor: Colors.white,
        titleTextStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w600,
          fontSize: 16,
          letterSpacing: -0.2,
          color: Colors.white,
        ),
        subtitleTextStyle: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w500,
          fontSize: 13,
          letterSpacing: 0,
          color: onSurfaceVariant,
        ),
        selectedColor: seed,
        tileColor: Colors.transparent,
        selectedTileColor: seed.withValues(alpha: AppTokens.accentWashAlpha),
      ),

      // Groups are separated by spacing, not by lines.
      dividerTheme: const DividerThemeData(
        color: Colors.transparent,
        space: 0,
        thickness: 0,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: palette.sheet,
        surfaceTintColor: Colors.transparent,
        // A dialog is the top-most L2 plane — let it cast a soft shadow so it
        // clearly floats above the scrim.
        elevation: 8,
        shadowColor: const Color(0x4D000000),
        shape: RoundedRectangleBorder(borderRadius: AppTokens.brLg),
        titleTextStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 20,
          letterSpacing: -0.3,
          color: Colors.white,
        ),
        contentTextStyle: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w500,
          fontSize: 14,
          letterSpacing: 0,
          color: onSurfaceVariant,
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.sheet,
        modalBackgroundColor: palette.sheet,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppTokens.rLg),
          ),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: palette.panel,
        contentTextStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w500,
          fontSize: 14,
          letterSpacing: 0,
          color: Colors.white,
        ),
        actionTextColor: seed,
        elevation: 0,
        insetPadding: const EdgeInsets.all(AppTokens.s3),
        shape: RoundedRectangleBorder(borderRadius: AppTokens.brMd),
      ),

      popupMenuTheme: PopupMenuThemeData(
        color: palette.sheet,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: AppTokens.brMd),
        textStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w500,
          fontSize: 14,
          color: Colors.white,
        ),
      ),

      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(
            palette.sheet,
          ),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(0),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: AppTokens.brMd),
          ),
        ),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.ink,
          foregroundColor: palette.onInk,
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.s5,
            vertical: AppTokens.s3,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppTokens.brMd),
          textStyle: const TextStyle(
            fontFamily: AppTokens.fontFamily,
            fontWeight: FontWeight.w700,
            fontSize: 14,
            letterSpacing: -0.1,
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: palette.ink,
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.s3,
            vertical: AppTokens.s2,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppTokens.brMd),
          textStyle: const TextStyle(
            fontFamily: AppTokens.fontFamily,
            fontWeight: FontWeight.w600,
            fontSize: 14,
            letterSpacing: -0.1,
          ),
        ),
      ),

      // Outlined buttons would draw a border by definition; render them tonal.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: AppTokens.surface(2),
          side: BorderSide.none,
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.s5,
            vertical: AppTokens.s3,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppTokens.brMd),
          textStyle: const TextStyle(
            fontFamily: AppTokens.fontFamily,
            fontWeight: FontWeight.w600,
            fontSize: 14,
            letterSpacing: -0.1,
          ),
        ),
      ),

      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: Colors.white,
          highlightColor: Colors.white.withValues(alpha: 0.06),
          shape: const CircleBorder(),
        ),
      ),

      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: AppTokens.surface(1),
          foregroundColor: onSurfaceVariant,
          selectedBackgroundColor: palette.ink,
          selectedForegroundColor: palette.onInk,
          side: BorderSide.none,
          shape: RoundedRectangleBorder(borderRadius: AppTokens.brPill),
        ),
      ),

      // Filled, never outlined.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppTokens.surface(1),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppTokens.s4,
          vertical: AppTokens.s3,
        ),
        hintStyle: TextStyle(
          fontFamily: AppTokens.fontFamily,
          color: Colors.white.withValues(alpha: AppTokens.aTertiary),
          fontWeight: FontWeight.w500,
        ),
        prefixIconColor: onSurfaceVariant,
        suffixIconColor: onSurfaceVariant,
      ),

      chipTheme: ChipThemeData(
        backgroundColor: AppTokens.surface(1),
        selectedColor: seed.withValues(alpha: AppTokens.accentWashAlpha),
        disabledColor: AppTokens.surface(1),
        side: BorderSide.none,
        showCheckmark: false,
        elevation: 0,
        pressElevation: 0,
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.s3,
          vertical: AppTokens.s2,
        ),
        shape: RoundedRectangleBorder(borderRadius: AppTokens.brPill),
        labelStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w600,
          fontSize: 13,
          letterSpacing: -0.1,
          color: Colors.white,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w600,
          fontSize: 13,
          color: seed,
        ),
      ),

      sliderTheme: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: seed,
        inactiveTrackColor: Colors.white.withValues(alpha: 0.10),
        thumbColor: seed,
        overlayColor: seed.withValues(alpha: 0.14),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
        trackShape: const RoundedRectSliderTrackShape(),
        valueIndicatorColor: seed,
        valueIndicatorTextStyle: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w800,
          color: AppTokens.onAccent(seed),
        ),
      ),

      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppTokens.onAccent(seed)
              : Colors.white.withValues(alpha: AppTokens.aSecondary),
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? seed
              : Colors.white.withValues(alpha: 0.10),
        ),
        trackOutlineColor:
            const WidgetStatePropertyAll<Color>(Colors.transparent),
        trackOutlineWidth: const WidgetStatePropertyAll<double>(0),
      ),

      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? seed
              : Colors.white.withValues(alpha: 0.10),
        ),
        checkColor: WidgetStatePropertyAll(AppTokens.onAccent(seed)),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),

      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? seed
              : Colors.white.withValues(alpha: AppTokens.aTertiary),
        ),
      ),

      tabBarTheme: TabBarThemeData(
        dividerColor: Colors.transparent,
        dividerHeight: 0,
        indicatorColor: seed,
        indicatorSize: TabBarIndicatorSize.label,
        labelColor: seed,
        unselectedLabelColor:
            Colors.white.withValues(alpha: AppTokens.aTertiary),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        labelStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 15,
          letterSpacing: -0.2,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w500,
          fontSize: 15,
          letterSpacing: -0.2,
        ),
      ),

      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        indicatorColor: seed.withValues(alpha: AppTokens.accentWashAlpha),
        indicatorShape: RoundedRectangleBorder(borderRadius: AppTokens.brPill),
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        elevation: 0,
        height: 64,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: AppTokens.iconMd,
            color: states.contains(WidgetState.selected)
                ? seed
                : Colors.white.withValues(alpha: AppTokens.aTertiary),
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: AppTokens.fontFamily,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
            color: states.contains(WidgetState.selected)
                ? seed
                : Colors.white.withValues(alpha: AppTokens.aTertiary),
          ),
        ),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: seed,
        linearTrackColor: Colors.white.withValues(alpha: 0.08),
        circularTrackColor: Colors.transparent,
        linearMinHeight: 3,
      ),

      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: palette.sheet,
          borderRadius: AppTokens.brSm,
        ),
        textStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w500,
          fontSize: 12,
          color: Colors.white,
        ),
      ),

      iconTheme: const IconThemeData(
        color: Colors.white,
        size: AppTokens.iconMd,
      ),

      splashColor: Colors.white.withValues(alpha: 0.04),
      highlightColor: Colors.white.withValues(alpha: 0.04),
    );
  }
}
