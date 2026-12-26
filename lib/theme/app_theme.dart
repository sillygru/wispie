import 'package:flutter/material.dart';
import '../presentation/components/app_icon.dart';
import '../presentation/components/tick_slider.dart';
import '../presentation/tokens/app_icons.dart';
import '../presentation/tokens/app_palette.dart';
import '../presentation/tokens/app_tokens.dart';

/// The app has one look: icon black, cream and blush. Only what shows the
/// playing song follows the cover, through `playingAccentProvider`.
///
/// Component themes are declared here in full, so no stock widget is left to be
/// styled where it is used.
abstract final class AppTheme {
  static final ThemeData theme = _build(AppPalette.brand);

  static ThemeData _build(AppPalette palette) {
    final Color seed = palette.ink;
    final Color background = palette.page;
    final colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: seed,
      onPrimary: palette.onInk,
      primaryContainer: palette.tile,
      onPrimaryContainer: palette.ink,
      secondary: seed,
      onSecondary: palette.onInk,
      secondaryContainer: palette.tile,
      onSecondaryContainer: palette.ink,
      tertiary: palette.accent,
      onTertiary: palette.onInk,
      tertiaryContainer: palette.tile,
      onTertiaryContainer: palette.ink,
      error: AppTokens.danger,
      onError: palette.onInk,
      errorContainer: palette.tile,
      onErrorContainer: AppTokens.danger,
      surface: background,
      onSurface: palette.ink,
      onSurfaceVariant: AppTokens.fgSecondary,
      surfaceDim: background,
      surfaceBright: palette.tile,
      surfaceContainerLowest: background,
      surfaceContainerLow: palette.panel,
      surfaceContainer: palette.panel,
      surfaceContainerHigh: palette.tile,
      surfaceContainerHighest: palette.tile,
      inverseSurface: palette.ink,
      onInverseSurface: palette.onInk,
      inversePrimary: palette.onInk,
      surfaceTint: Colors.transparent,
      shadow: Colors.transparent,
      // Backstop: any Material widget that still reaches for an outline colour
      // of its own draws nothing.
      outline: Colors.transparent,
      outlineVariant: Colors.transparent,
    );

    final onSurfaceVariant = AppTokens.fgSecondary;

    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppTokens.s5),
      borderSide: BorderSide.none,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: AppTokens.fontFamily,
      extensions: [palette],
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      splashFactory: NoSplash.splashFactory,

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
      ).apply(
        bodyColor: AppTokens.fgPrimary,
        displayColor: AppTokens.fgPrimary,
      ),

      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 16,
          letterSpacing: -0.3,
          color: AppTokens.fgPrimary,
        ),
      ),

      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) => const AppIcon(AppIcons.arrowBack),
        closeButtonIconBuilder: (_) => const AppIcon(AppIcons.close),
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
        textColor: AppTokens.fgPrimary,
        titleTextStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w600,
          fontSize: 16,
          letterSpacing: -0.2,
          color: AppTokens.fgPrimary,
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
        elevation: 0,
        alignment: Alignment.bottomCenter,
        barrierColor:
            AppTokens.black.withValues(alpha: AppTokens.sheetScrimAlpha),
        constraints: const BoxConstraints(minWidth: 420, maxWidth: 420),
        insetPadding: const EdgeInsets.fromLTRB(
          AppTokens.s2 + 2,
          AppTokens.s5,
          AppTokens.s2 + 2,
          AppTokens.s3,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.rSheet),
        ),
        titleTextStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 20,
          letterSpacing: -0.3,
          color: AppTokens.fgPrimary,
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
            top: Radius.circular(AppTokens.rSheet),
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
          color: AppTokens.fgPrimary,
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
          color: AppTokens.fgPrimary,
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
          minimumSize: const Size(64, 50),
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.s5,
            vertical: AppTokens.s3,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppTokens.brPill),
          textStyle: const TextStyle(
            fontFamily: AppTokens.fontFamily,
            fontWeight: FontWeight.w600,
            fontSize: 15,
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
          shape: RoundedRectangleBorder(borderRadius: AppTokens.brPill),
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
          foregroundColor: AppTokens.fgPrimary,
          backgroundColor: AppTokens.surface(2),
          side: BorderSide.none,
          minimumSize: const Size(64, 50),
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.s5,
            vertical: AppTokens.s3,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppTokens.brPill),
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
          foregroundColor: AppTokens.fgPrimary,
          highlightColor: AppTokens.fgPrimary.withValues(alpha: 0.06),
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
        fillColor: AppTokens.wellFill,
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder,
        errorBorder: fieldBorder,
        focusedErrorBorder: fieldBorder,
        disabledBorder: fieldBorder,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppTokens.gutter,
          vertical: AppTokens.s4 - 2,
        ),
        hintStyle: TextStyle(
          fontFamily: AppTokens.fontFamily,
          color: AppTokens.fgTertiary,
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
          color: AppTokens.fgPrimary,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontWeight: FontWeight.w600,
          fontSize: 13,
          color: seed,
        ),
      ),

      sliderTheme: SliderThemeData(
        trackHeight: TickSliderTrack.height,
        activeTrackColor: seed,
        inactiveTrackColor: AppTokens.fg(0.22),
        disabledActiveTrackColor: AppTokens.fgTertiary,
        disabledInactiveTrackColor: AppTokens.fg(0.12),
        thumbColor: seed,
        disabledThumbColor: AppTokens.fgTertiary,
        overlayColor: Colors.transparent,
        activeTickMarkColor: Colors.transparent,
        inactiveTickMarkColor: Colors.transparent,
        disabledActiveTickMarkColor: Colors.transparent,
        disabledInactiveTickMarkColor: Colors.transparent,
        trackShape: const TickSliderTrack(),
        thumbShape: const TickSliderThumb(),
        overlayShape: SliderComponentShape.noOverlay,
        showValueIndicator: ShowValueIndicator.never,
      ),

      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? palette.onInk
              : AppTokens.fgSecondary,
        ),
        thumbIcon: const WidgetStatePropertyAll(
          Icon(null, size: AppTokens.iconMd),
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? seed
              : AppTokens.surface(2),
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        trackOutlineColor:
            const WidgetStatePropertyAll<Color>(Colors.transparent),
        trackOutlineWidth: const WidgetStatePropertyAll<double>(0),
      ),

      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? seed
              : AppTokens.fgPrimary.withValues(alpha: 0.10),
        ),
        checkColor: WidgetStatePropertyAll(palette.onInk),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),

      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? seed
              : AppTokens.fgTertiary,
        ),
      ),

      tabBarTheme: TabBarThemeData(
        dividerColor: Colors.transparent,
        dividerHeight: 0,
        indicatorColor: seed,
        indicatorSize: TabBarIndicatorSize.label,
        labelColor: seed,
        unselectedLabelColor: AppTokens.fgTertiary,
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
                : AppTokens.fgTertiary,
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
                : AppTokens.fgTertiary,
          ),
        ),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: seed,
        linearTrackColor: AppTokens.fgPrimary.withValues(alpha: 0.08),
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
          color: AppTokens.fgPrimary,
        ),
      ),

      iconTheme: const IconThemeData(
        color: AppTokens.fgPrimary,
        size: AppTokens.iconMd,
      ),

      splashColor: AppTokens.fgPrimary.withValues(alpha: 0.04),
      highlightColor: AppTokens.fgPrimary.withValues(alpha: 0.04),
    );
  }
}
