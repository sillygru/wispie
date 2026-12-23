import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'l10n/app_localizations.dart';
import 'providers/locale_provider.dart';
import 'presentation/widgets/collection_accent_scope.dart';
import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyEvent,
        LogicalKeyboardKey,
        SystemNavigator,
        rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:audio_session/audio_session.dart';
import 'package:window_manager/window_manager.dart';
import 'dart:async';
import 'dart:io';
import 'presentation/components/popup_scroll_dismiss.dart';
import 'presentation/widgets/app_feedback_host.dart';
import 'presentation/screens/main_screen.dart';
import 'presentation/screens/setup_screen.dart';
import 'presentation/motion/motion.dart';
import 'presentation/motion/display_corners.dart';
import 'presentation/player_panel/player_panel.dart';
import 'presentation/widgets/orientation_policy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'providers/setup_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/theme_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/providers.dart';
import 'services/app_icon_service.dart';
import 'services/wispie_cache.dart';
import 'services/storage_service.dart';
import 'services/database_service.dart';
import 'services/debug_sandbox.dart';
import 'services/permission_service.dart';
import 'services/power_state_service.dart';
import 'services/color_extraction_service.dart';
import 'services/update_service.dart';
import 'services/passive_art_fetcher_service.dart';
import 'services/sync_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'domain/services/version_tracker.dart';
import 'providers/version_provider.dart';
import 'presentation/widgets/downgrade_warning_dialog.dart';
import 'presentation/widgets/update_available_dialog.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DebugSandbox.init();

  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      const ['Archivo'],
      await rootBundle.loadString('assets/fonts/Archivo-OFL.txt'),
    );
  });

  // Touch samples don't align with 120 Hz vsync; unresampled scrolling judders.
  if (Platform.isAndroid || Platform.isIOS) {
    GestureBinding.instance
      ..resamplingEnabled = true
      ..samplingOffset = const Duration(milliseconds: -16);
  }

  // Linux and Windows have no platform implementations for audio_session or
  // audio_service; playback goes through just_audio_media_kit instead. SQLite
  // needs no per-platform setup: the core bundles it.
  final isMediaKitDesktop = Platform.isLinux || Platform.isWindows;

  if (isMediaKitDesktop) {
    JustAudioMediaKit.ensureInitialized();
  }

  PaintingBinding.instance.imageCache.maximumSize = 250;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 40 * 1024 * 1024;

  // Not awaited: nothing blocks on it, and a platform without the channel just
  // leaves it reporting "not saving power" forever.
  unawaited(PowerStateService.instance.initialize());

  final storage = StorageService();
  final isSetupComplete = await storage.getIsSetupComplete();

  final prefs = await SharedPreferences.getInstance();
  final username = prefs.getString('username');
  if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
    unawaited(AppIconService.apply(
        AppIconStyle.fromId(prefs.getString('app_icon_style'))));
  }

  final packageInfoFuture = PackageInfo.fromPlatform();
  await Future.wait([
    if (!isMediaKitDesktop) _setupAudioSession(),
    if (!isMediaKitDesktop) _setupJustAudioBackground(),
    DatabaseService.instance.init(),
    storage.setIsLocalMode(true),
    _initDesktopWindow(prefs),
    packageInfoFuture,
  ]);
  final packageInfo = await packageInfoFuture;

  final versionChange =
      await VersionTracker.evaluate(prefs, packageInfo.version);

  runApp(ProviderScope(
    overrides: [
      versionChangeProvider.overrideWithValue(versionChange),
      setupProvider
          .overrideWith(() => InitializedSetupNotifier(isSetupComplete)),
      authProvider.overrideWith(() => PreloadedAuthNotifier(username)),
    ],
    child: const WispieApp(),
  ));
  unawaited(SyncService.instance.init());
}

const _kWindowWidthKey = 'desktop_window_width_v1';
const _kWindowHeightKey = 'desktop_window_height_v1';
const _kWindowMaximizedKey = 'desktop_window_maximized_v1';

/// Launches maximized unless the user last left the window restored, in which
/// case the last restored size is used.
Future<void> _initDesktopWindow(SharedPreferences prefs) async {
  if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) return;
  try {
    await windowManager.ensureInitialized();
    final width = prefs.getDouble(_kWindowWidthKey);
    final height = prefs.getDouble(_kWindowHeightKey);
    final maximized = prefs.getBool(_kWindowMaximizedKey) ?? true;
    final options = WindowOptions(
      minimumSize: const Size(360, 540),
      size: width != null && height != null
          ? Size(width, height)
          : const Size(1280, 800),
      center: true,
      title: 'wispie',
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      if (maximized) {
        try {
          await windowManager.maximize();
        } on Exception catch (e) {
          debugPrint('Desktop maximize failed: $e');
        }
      }
      await windowManager.show();
      await windowManager.focus();
    });
    windowManager.addListener(_WindowStateSaver(prefs));
  } on Exception catch (e) {
    debugPrint('Desktop window init failed: $e');
  }
}

/// Wraps [inner] so it stops matching while a text field owns focus.
///
/// Characters reach a text field through the platform text input plugin, not
/// through the framework key event, and the embedder forwards a key only when
/// the framework left it unhandled. An app-wide shortcut therefore cannot be
/// made harmless by doing nothing inside its callback: [CallbackShortcuts]
/// reports every accepted key as handled, so a space matched by a playback
/// shortcut never reaches the field being typed into. Declining in [accepts]
/// leaves the event unhandled and lets the character through.
class EditableAwareActivator extends ShortcutActivator {
  const EditableAwareActivator(this.inner);

  final ShortcutActivator inner;

  static bool _editing() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    return context.widget is EditableText ||
        context.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  @override
  Iterable<LogicalKeyboardKey>? get triggers => inner.triggers;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) {
    if (_editing()) return false;
    return inner.accepts(event, state);
  }

  @override
  String debugDescribeKeys() => inner.debugDescribeKeys();
}

class _WindowStateSaver with WindowListener {
  _WindowStateSaver(this._prefs);

  final SharedPreferences _prefs;

  Future<void> _save() async {
    try {
      if (await windowManager.isMaximized() ||
          await windowManager.isFullScreen()) {
        await _prefs.setBool(_kWindowMaximizedKey, true);
        return;
      }
      final size = await windowManager.getSize();
      await _prefs.setDouble(_kWindowWidthKey, size.width);
      await _prefs.setDouble(_kWindowHeightKey, size.height);
      await _prefs.setBool(_kWindowMaximizedKey, false);
    } on Exception catch (e) {
      debugPrint('Failed to persist window state: $e');
    }
  }

  @override
  void onWindowResized() => _save();

  @override
  void onWindowMaximize() => _save();

  @override
  void onWindowUnmaximize() => _save();

  @override
  void onWindowEnterFullScreen() => _save();

  @override
  void onWindowLeaveFullScreen() => _save();
}

Future<void> _setupAudioSession() async {
  try {
    await AudioSession.instance.then((session) =>
        session.configure(const AudioSessionConfiguration.music()));
  } catch (e) {
    debugPrint('Failed to initialize AudioSession: $e');
  }
}

Future<void> _setupJustAudioBackground() async {
  try {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.sillygru.wispie.channel.audio',
      androidNotificationChannelName: 'Audio playback',
      androidNotificationChannelDescription: 'Playback controls',
      androidNotificationIcon: 'drawable/ic_stat_music_note',
      // Retain foreground state on pause so EMUI/Huawei power management does
      // not evict the media session or terminate media button routing.
      // androidNotificationOngoing is omitted (defaults to false) because
      // when androidStopForegroundOnPause is false, the active foreground service
      // keeps the notification ongoing and audio_service asserts
      // (!androidNotificationOngoing || androidStopForegroundOnPause).
      androidStopForegroundOnPause: false,
      androidShowNotificationBadge: true,
    );
  } catch (e) {
    // Never block startup on background-audio binding failures (e.g. missing
    // <service> declaration on a misbuilt APK). UI still opens; playback
    // degrades to foreground-only until the manifest is fixed.
    debugPrint('Failed to initialize JustAudioBackground: $e');
  }
}

class InitializedSetupNotifier extends SetupNotifier {
  final bool initialValue;
  InitializedSetupNotifier(this.initialValue);
  @override
  bool build() => initialValue;
}

class WispieApp extends ConsumerStatefulWidget {
  const WispieApp({super.key});

  @override
  ConsumerState<WispieApp> createState() => _WispieAppState();
}

class _WispieAppState extends ConsumerState<WispieApp>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  bool _updateDialogShown = false;
  BorderRadius? _displayCorners;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_refreshDisplayCorners());
      unawaited(WispieCache.instance.init());
      unawaited(ColorExtractionService.init());
      unawaited(WispieCache.instance.runMaintenance());
      PassiveArtFetcherService.instance.init(ref);
      // POST_NOTIFICATIONS is required on Android 13+ for the media
      // notification to appear. Fire-and-forget so startup is not blocked;
      // on older Android it is a no-op (auto-granted).
      unawaited(PermissionService.instance.ensureNotificationPermission());
      if (ref.read(versionChangeProvider).kind ==
          VersionChangeKind.downgraded) {
        unawaited(_handleDowngrade());
        return;
      }
      unawaited(
        ref.read(updateCheckProvider.notifier).prime().then((_) {
          if (mounted) _checkAndShowUpdateDialog();
        }).catchError((_) {}),
      );
    });
  }

  Future<void> _handleDowngrade() async {
    final change = ref.read(versionChangeProvider);
    final ctx = _navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final choice = await showDowngradeWarningDialog(
      ctx,
      previousVersion: change.previous ?? '?',
      currentVersion: change.current,
    );
    switch (choice) {
      case DowngradeChoice.risk:
        await VersionTracker.acceptCurrent(
          await SharedPreferences.getInstance(),
          change.current,
        );
      case DowngradeChoice.update:
        await UpdateService().openLatestRelease(
          url: Uri.parse(UpdateService.latestReleaseUrl),
        );
        _quit();
      case DowngradeChoice.quit:
      case null:
        _quit();
    }
  }

  void _quit() {
    if (Platform.isAndroid) {
      SystemNavigator.pop();
    } else {
      exit(0);
    }
  }

  @override
  void dispose() {
    _cornersRefresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _checkAndShowUpdateDialog() async {
    if (_updateDialogShown) return;
    // Don't interrupt the setup flow.
    if (!ref.read(setupProvider)) return;

    final state = ref.read(updateCheckProvider);
    if (!state.hasUpdate) return;

    try {
      final dismissed =
          await UpdateService.isVersionDismissed(state.latestTag!);
      if (!mounted || _updateDialogShown || dismissed) return;

      _updateDialogShown = true;
      final dialogContext = _navigatorKey.currentContext;
      if (dialogContext == null || !dialogContext.mounted) return;
      showUpdateAvailableDialog(
        dialogContext,
        currentVersion: state.currentVersion,
        newVersion: state.latestVersionLabel ?? state.latestTag!,
        dismissalTag: state.latestTag!,
        releaseUrl:
            state.releaseUrl ?? Uri.parse(UpdateService.latestReleaseUrl),
      );
    } catch (_) {
      // Fail silently — update dialogs are best-effort.
    }
  }

  Future<void> _refreshDisplayCorners() async {
    final corners = await readDisplayCorners();
    if (mounted && corners != _displayCorners) {
      setState(() => _displayCorners = corners);
    }
  }

  Timer? _cornersRefresh;

  @override
  void didChangeMetrics() {
    // Also fires on every IME frame; read the corners once it settles.
    _cornersRefresh?.cancel();
    _cornersRefresh = Timer(const Duration(milliseconds: 120), () {
      if (mounted) unawaited(_refreshDisplayCorners());
    });
  }

  @override
  void didHaveMemoryPressure() {
    ref.read(audioPlayerManagerProvider).onMemoryPressure();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (Platform.isIOS && state != AppLifecycleState.resumed) {
      unawaited(ref.read(audioPlayerManagerProvider).forceFlushCurrentStats());
    }
    if (state == AppLifecycleState.resumed) {
      Future<void>.delayed(
        const Duration(milliseconds: 800),
        () => unawaited(_onAppForeground()),
      );
    } else if (state == AppLifecycleState.paused) {
      FocusManager.instance.primaryFocus?.unfocus();
      SyncService.instance.onBackground();
    }
  }

  Future<void> _onAppForeground() async {
    SyncService.instance.onForeground();
  }

  static final bool _isDesktop =
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  Map<ShortcutActivator, VoidCallback> _playbackShortcuts() {
    final player = ref.read(audioPlayerManagerProvider);
    void seekBy(Duration delta) {
      final target = player.player.position + delta;
      player.player.seek(target < Duration.zero ? Duration.zero : target);
    }

    void adjustVolume(double delta) {
      player.setUserVolume(player.userVolumeNotifier.value + delta);
    }

    final playPause = player.togglePlayPause;
    // Media keys are hardware keys with no text representation, so they stay
    // live even while a text field is focused.
    final mediaKeys = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.mediaPlayPause): playPause,
      const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () =>
          player.player.seekToNext(),
      const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): () =>
          player.player.seekToPrevious(),
    };
    // Everything else is wrapped in [EditableAwareActivator]. Declining to
    // match is the only fix: doing nothing inside the callback is not enough,
    // because the embedder forwards a key to the text input plugin only when
    // the framework left it unhandled.
    final typingKeys = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.space): playPause,
      for (final meta in [true, false]) ...{
        SingleActivator(LogicalKeyboardKey.arrowRight,
            meta: meta, control: !meta): player.player.seekToNext,
        SingleActivator(LogicalKeyboardKey.arrowLeft,
            meta: meta, control: !meta): player.player.seekToPrevious,
      },
      const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () =>
          seekBy(const Duration(seconds: 10)),
      const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () =>
          seekBy(const Duration(seconds: -10)),
      const SingleActivator(LogicalKeyboardKey.arrowUp, control: true): () =>
          adjustVolume(0.05),
      const SingleActivator(LogicalKeyboardKey.arrowDown, control: true): () =>
          adjustVolume(-0.05),
    };
    return {
      ...mediaKeys,
      for (final entry in typingKeys.entries)
        EditableAwareActivator(entry.key): entry.value,
      // Esc as a global back. Screens that own Esc (player, search) bind it
      // deeper in the focus tree, so they keep their own behaviour; this only
      // catches the pushes that had none, like Settings. With no route left to
      // pop, fall back to the Home tab instead of doing nothing, which is what
      // a second Esc on Settings should feel like.
      EditableAwareActivator(
        const SingleActivator(LogicalKeyboardKey.escape),
      ): _goBack,
    };
  }

  /// Pops the top route, or returns to Home when there is nothing to pop.
  Future<void> _goBack() async {
    final navigator = _navigatorKey.currentState;
    if (navigator != null && await navigator.maybePop()) return;
    // The player is not a route, so it is the last thing between the current
    // screen and Home.
    if (PlayerPanel.isVisible) {
      PlayerPanel.close();
      return;
    }
    ref.read(homeNavigationProvider.notifier).goHome();
  }

  @override
  Widget build(BuildContext context) {
    final (curvedScrollbar, scrollbarRadius) = ref.watch(
      settingsProvider.select((settings) =>
          (settings.curvedScrollbarEnabled, settings.scrollbarCornerRadius)),
    );
    final authState = ref.watch(authProvider);
    final isSetupComplete = ref.watch(setupProvider);
    final themeState = ref.watch(themeProvider);
    // Above MediaQuery, so the root theme tween reads the platform directly.
    final platformPolicy = MotionPolicy.fromPlatform();

    return MaterialApp(
      title: 'wispie',
      locale: ref.watch(localeProvider),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      navigatorObservers: [PopupScrollDismiss.observer],
      // One scroll feel for every scrollable in the app. Screens opt out only
      // when they need a different physical metaphor, not per platform.
      scrollBehavior: MotionScrollBehavior(
        displayCorners: curvedScrollbar
            ? _displayCorners ?? BorderRadius.zero
            : BorderRadius.zero,
        cornerRadiusOverride:
            curvedScrollbar ? scrollbarRadius.logicalPixels?.toDouble() : null,
      ),
      builder: (context, child) {
        // Above the navigator: feedback posted by a screen that is closing still
        // lands, and every message uses one column from the top of the window.
        final content = MotionScope(
          policy: MotionPolicy(
            reduceMotion: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
          ),
          child: Stack(
            children: [
              PopupScrollDismiss(child: child ?? const SizedBox.shrink()),
              const AppFeedbackHost(),
            ],
          ),
        );
        if (!_isDesktop) return content;
        return CallbackShortcuts(
          bindings: _playbackShortcuts(),
          child: Focus(autofocus: true, child: content),
        );
      },
      theme: AppTheme.getTheme(themeState),
      home: OrientationPolicy(
        child: AnimatedTheme(
          data: AppTheme.getTheme(themeState),
          duration: platformPolicy.duration(MotionTokens.slow),
          curve: MotionTokens.inOutCurve,
          child: _AnimatedAppAccent(
            accent: themeState.extractedColor,
            isNeutral: themeState.isNeutralCover,
            child: (!isSetupComplete || !authState.isAuthenticated)
                ? const SetupScreen()
                : MainScreen(displayCorners: _displayCorners),
          ),
        ),
      ),
    );
  }
}

/// Eases the app-wide accent between palettes (track changes, entering or
/// leaving an artist / album page) at the same pace as the [AnimatedTheme]
/// around it, instead of snapping. The blend itself is linear: an eased colour
/// transition spends most of its time in the muddy middle of the blend.
class _AnimatedAppAccent extends StatelessWidget {
  final Color? accent;
  final bool isNeutral;
  final Widget child;

  const _AnimatedAppAccent({
    required this.accent,
    required this.isNeutral,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // Always installs the scope: inserting it later would remount the app.
    final target = accent ?? Theme.of(context).colorScheme.primary;
    return MotionColorLerp(
      color: target,
      duration: MotionTokens.slow,
      builder: (context, value) => CollectionAccentScope(
        accent: value,
        isNeutral: isNeutral,
        child: child,
      ),
    );
  }
}
