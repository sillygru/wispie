import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/services/audio_share.dart';
import '../models/song.dart';
import '../services/app_icon_service.dart';
import '../models/quick_action_config.dart';

enum ScrollbarCornerRadius {
  automatic(null),
  square(0),
  small(16),
  medium(32),
  large(48),
  extraLarge(64);

  const ScrollbarCornerRadius(this.logicalPixels);

  final int? logicalPixels;
}

enum BottomNavCornerStyle { standard, screen, custom }

class SettingsState {
  static const int defaultBottomNavCornerRadius = 18;
  static const int maxBottomNavCornerRadius = 64;

  final VisualizerMode visualizerMode;
  final bool autoHideBottomBarOnScroll;
  final bool autoPauseOnVolumeZero;
  final bool autoResumeOnVolumeRestore;
  final SongSortOrder sortOrder;
  final bool showSongDuration;
  final bool animatedSoundWaveEnabled;
  final ProgressBarType progressBarType;
  bool get showWaveform => progressBarType != ProgressBarType.basic;
  final bool waveformHapticsEnabled;
  final double fadeOutDuration;
  final double fadeInDuration;
  final double delayDuration;
  final QuickActionConfig quickActionConfig;
  final AudioShareMode audioShareMode;
  final int autoBackupFrequencyHours;
  final int autoBackupDeleteAfterDays;
  final bool preventDuplicateTracks;
  final bool preventMergedDuplicates;
  final bool extractFeatArtists;
  final int minimumFileSizeBytes;
  final int minimumTrackDurationMs;
  final bool includeVideos;
  final double playFadeDuration;
  final double pauseFadeDuration;
  final bool keepScreenAwakeOnLyrics;
  final bool desktopSidebarEnabled;
  final PlayerCoverSizingMode coverSizingMode;
  final bool beatReactiveCoverEnabled;
  final bool beatReactiveParticlesEnabled;
  final PlayerMotionIntensity coverMotionIntensity;
  final PlayerMotionIntensity particleMotionIntensity;
  final double coverMotionCustomIntensity;
  final double particleMotionCustomIntensity;
  final int playerMotionLatencyMs;
  final bool showQuickPicks;
  final bool showRecentQueues;
  final bool showForYou;

  /// Whether the online (YouTube) catalogue is offered at all. Off hides the
  /// tab and every account entry point; nothing here talks to YouTube.
  final bool youtubeEnabled;
  final String lyricsTargetLanguage;
  final bool lyricsAutoTranslate;
  final String lyricsTranslationMode;
  final bool lyricsSimulatedRichSyncEnabled;
  final double lyricsTimingOffsetSeconds;
  final bool autoSyncEnabled;
  final bool syncSettingsEnabled;
  final bool fullBleedDesignEnabled;
  final bool curvedScrollbarEnabled;
  final ScrollbarCornerRadius scrollbarCornerRadius;
  final BottomNavCornerStyle bottomNavCornerStyle;
  final int bottomNavCornerRadius;
  final bool playerSwipeChangesPane;
  final AppIconStyle appIconStyle;
  final bool spinArtworkWhilePlaying;

  SettingsState({
    this.visualizerMode = VisualizerMode.synced,
    this.autoHideBottomBarOnScroll = true,
    this.autoPauseOnVolumeZero = true,
    this.autoResumeOnVolumeRestore = true,
    this.sortOrder = SongSortOrder.title,
    this.showSongDuration = false,
    this.animatedSoundWaveEnabled = true,
    ProgressBarType? progressBarType,
    bool? showWaveform,
    this.waveformHapticsEnabled = true,
    this.fadeOutDuration = 0.0,
    this.fadeInDuration = 0.0,
    this.delayDuration = 0.0,
    QuickActionConfig? quickActionConfig,
    this.audioShareMode = AudioShareMode.ask,
    this.autoBackupFrequencyHours = 0,
    this.autoBackupDeleteAfterDays = 0,
    this.preventDuplicateTracks = true,
    this.preventMergedDuplicates = true,
    this.extractFeatArtists = false,
    this.minimumFileSizeBytes = 102400,
    this.minimumTrackDurationMs = 10000,
    this.includeVideos = true,
    this.playFadeDuration = 0.3,
    this.pauseFadeDuration = 0.3,
    this.keepScreenAwakeOnLyrics = true,
    this.desktopSidebarEnabled = true,
    this.coverSizingMode = PlayerCoverSizingMode.autoFit,
    this.beatReactiveCoverEnabled = true,
    this.beatReactiveParticlesEnabled = true,
    this.coverMotionIntensity = PlayerMotionIntensity.subtle,
    this.particleMotionIntensity = PlayerMotionIntensity.bold,
    this.coverMotionCustomIntensity = 0.5,
    this.particleMotionCustomIntensity = 0.5,
    this.playerMotionLatencyMs = 80,
    this.showQuickPicks = true,
    this.showRecentQueues = true,
    this.showForYou = true,
    this.youtubeEnabled = true,
    this.lyricsTargetLanguage = 'es',
    this.lyricsAutoTranslate = false,
    this.lyricsTranslationMode = 'subtext',
    this.lyricsSimulatedRichSyncEnabled = false,
    this.lyricsTimingOffsetSeconds = 0,
    this.autoSyncEnabled = true,
    this.syncSettingsEnabled = true,
    this.fullBleedDesignEnabled = true,
    this.curvedScrollbarEnabled = true,
    this.scrollbarCornerRadius = ScrollbarCornerRadius.automatic,
    this.bottomNavCornerStyle = BottomNavCornerStyle.standard,
    this.bottomNavCornerRadius = defaultBottomNavCornerRadius,
    this.playerSwipeChangesPane = true,
    this.appIconStyle = AppIconStyle.newIcon,
    this.spinArtworkWhilePlaying = false,
  })  : progressBarType = progressBarType ??
            (showWaveform != null
                ? (showWaveform
                    ? ProgressBarType.reactive
                    : ProgressBarType.basic)
                : ProgressBarType.reactive),
        quickActionConfig = quickActionConfig ?? QuickActionConfig.defaults;

  SettingsState copyWith({
    VisualizerMode? visualizerMode,
    bool? autoHideBottomBarOnScroll,
    bool? autoPauseOnVolumeZero,
    bool? autoResumeOnVolumeRestore,
    SongSortOrder? sortOrder,
    bool? showSongDuration,
    bool? animatedSoundWaveEnabled,
    ProgressBarType? progressBarType,
    bool? showWaveform,
    bool? waveformHapticsEnabled,
    double? fadeOutDuration,
    double? fadeInDuration,
    double? delayDuration,
    QuickActionConfig? quickActionConfig,
    AudioShareMode? audioShareMode,
    int? autoBackupFrequencyHours,
    int? autoBackupDeleteAfterDays,
    bool? preventDuplicateTracks,
    bool? preventMergedDuplicates,
    bool? extractFeatArtists,
    int? minimumFileSizeBytes,
    int? minimumTrackDurationMs,
    bool? includeVideos,
    double? playFadeDuration,
    double? pauseFadeDuration,
    bool? keepScreenAwakeOnLyrics,
    bool? desktopSidebarEnabled,
    PlayerCoverSizingMode? coverSizingMode,
    bool? beatReactiveCoverEnabled,
    bool? beatReactiveParticlesEnabled,
    PlayerMotionIntensity? coverMotionIntensity,
    PlayerMotionIntensity? particleMotionIntensity,
    double? coverMotionCustomIntensity,
    double? particleMotionCustomIntensity,
    int? playerMotionLatencyMs,
    bool? showQuickPicks,
    bool? showRecentQueues,
    bool? showForYou,
    bool? youtubeEnabled,
    String? lyricsTargetLanguage,
    bool? lyricsAutoTranslate,
    String? lyricsTranslationMode,
    bool? lyricsSimulatedRichSyncEnabled,
    double? lyricsTimingOffsetSeconds,
    bool? autoSyncEnabled,
    bool? syncSettingsEnabled,
    bool? fullBleedDesignEnabled,
    bool? curvedScrollbarEnabled,
    ScrollbarCornerRadius? scrollbarCornerRadius,
    BottomNavCornerStyle? bottomNavCornerStyle,
    int? bottomNavCornerRadius,
    bool? playerSwipeChangesPane,
    AppIconStyle? appIconStyle,
    bool? spinArtworkWhilePlaying,
  }) {
    return SettingsState(
      visualizerMode: visualizerMode ?? this.visualizerMode,
      autoHideBottomBarOnScroll:
          autoHideBottomBarOnScroll ?? this.autoHideBottomBarOnScroll,
      autoPauseOnVolumeZero:
          autoPauseOnVolumeZero ?? this.autoPauseOnVolumeZero,
      autoResumeOnVolumeRestore:
          autoResumeOnVolumeRestore ?? this.autoResumeOnVolumeRestore,
      sortOrder: sortOrder ?? this.sortOrder,
      showSongDuration: showSongDuration ?? this.showSongDuration,
      animatedSoundWaveEnabled:
          animatedSoundWaveEnabled ?? this.animatedSoundWaveEnabled,
      progressBarType: progressBarType ??
          (showWaveform != null
              ? (showWaveform
                  ? ProgressBarType.reactive
                  : ProgressBarType.basic)
              : this.progressBarType),
      waveformHapticsEnabled:
          waveformHapticsEnabled ?? this.waveformHapticsEnabled,
      fadeOutDuration: fadeOutDuration ?? this.fadeOutDuration,
      fadeInDuration: fadeInDuration ?? this.fadeInDuration,
      delayDuration: delayDuration ?? this.delayDuration,
      quickActionConfig: quickActionConfig ?? this.quickActionConfig,
      audioShareMode: audioShareMode ?? this.audioShareMode,
      autoBackupFrequencyHours:
          autoBackupFrequencyHours ?? this.autoBackupFrequencyHours,
      autoBackupDeleteAfterDays:
          autoBackupDeleteAfterDays ?? this.autoBackupDeleteAfterDays,
      preventDuplicateTracks:
          preventDuplicateTracks ?? this.preventDuplicateTracks,
      preventMergedDuplicates:
          preventMergedDuplicates ?? this.preventMergedDuplicates,
      extractFeatArtists: extractFeatArtists ?? this.extractFeatArtists,
      minimumFileSizeBytes: minimumFileSizeBytes ?? this.minimumFileSizeBytes,
      minimumTrackDurationMs:
          minimumTrackDurationMs ?? this.minimumTrackDurationMs,
      includeVideos: includeVideos ?? this.includeVideos,
      playFadeDuration: playFadeDuration ?? this.playFadeDuration,
      pauseFadeDuration: pauseFadeDuration ?? this.pauseFadeDuration,
      keepScreenAwakeOnLyrics:
          keepScreenAwakeOnLyrics ?? this.keepScreenAwakeOnLyrics,
      desktopSidebarEnabled:
          desktopSidebarEnabled ?? this.desktopSidebarEnabled,
      playerSwipeChangesPane:
          playerSwipeChangesPane ?? this.playerSwipeChangesPane,
      coverSizingMode: coverSizingMode ?? this.coverSizingMode,
      beatReactiveCoverEnabled:
          beatReactiveCoverEnabled ?? this.beatReactiveCoverEnabled,
      beatReactiveParticlesEnabled:
          beatReactiveParticlesEnabled ?? this.beatReactiveParticlesEnabled,
      coverMotionIntensity: coverMotionIntensity ?? this.coverMotionIntensity,
      particleMotionIntensity:
          particleMotionIntensity ?? this.particleMotionIntensity,
      coverMotionCustomIntensity:
          coverMotionCustomIntensity ?? this.coverMotionCustomIntensity,
      particleMotionCustomIntensity:
          particleMotionCustomIntensity ?? this.particleMotionCustomIntensity,
      playerMotionLatencyMs:
          playerMotionLatencyMs ?? this.playerMotionLatencyMs,
      showQuickPicks: showQuickPicks ?? this.showQuickPicks,
      showRecentQueues: showRecentQueues ?? this.showRecentQueues,
      showForYou: showForYou ?? this.showForYou,
      youtubeEnabled: youtubeEnabled ?? this.youtubeEnabled,
      lyricsTargetLanguage: lyricsTargetLanguage ?? this.lyricsTargetLanguage,
      lyricsAutoTranslate: lyricsAutoTranslate ?? this.lyricsAutoTranslate,
      lyricsTranslationMode:
          lyricsTranslationMode ?? this.lyricsTranslationMode,
      lyricsSimulatedRichSyncEnabled:
          lyricsSimulatedRichSyncEnabled ?? this.lyricsSimulatedRichSyncEnabled,
      lyricsTimingOffsetSeconds:
          lyricsTimingOffsetSeconds ?? this.lyricsTimingOffsetSeconds,
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      syncSettingsEnabled: syncSettingsEnabled ?? this.syncSettingsEnabled,
      fullBleedDesignEnabled:
          fullBleedDesignEnabled ?? this.fullBleedDesignEnabled,
      curvedScrollbarEnabled:
          curvedScrollbarEnabled ?? this.curvedScrollbarEnabled,
      scrollbarCornerRadius:
          scrollbarCornerRadius ?? this.scrollbarCornerRadius,
      bottomNavCornerStyle: bottomNavCornerStyle ?? this.bottomNavCornerStyle,
      bottomNavCornerRadius:
          bottomNavCornerRadius ?? this.bottomNavCornerRadius,
      appIconStyle: appIconStyle ?? this.appIconStyle,
      spinArtworkWhilePlaying:
          spinArtworkWhilePlaying ?? this.spinArtworkWhilePlaying,
    );
  }
}

class SettingsNotifier extends Notifier<SettingsState> {
  static const _keyVisualizerEnabled = 'visualizer_enabled';
  static const _keyVisualizerMode = 'visualizer_mode';
  static const _keyAutoHideBottomBarOnScroll = 'auto_hide_bottom_bar_on_scroll';
  static const _keyAutoPauseOnVolumeZero = 'auto_pause_on_volume_zero';
  static const _keyAutoResumeOnVolumeRestore = 'auto_resume_on_volume_restore';
  static const _keySortOrder = 'sort_order';
  static const _keyShowSongDuration = 'show_song_duration';
  static const _keyAnimatedSoundWaveEnabled = 'animated_sound_wave_enabled';
  static const _keyShowWaveform = 'show_waveform';
  static const _keyProgressBarType = 'progress_bar_type';
  static const _keyWaveformHapticsEnabled = 'waveform_haptics_enabled';
  static const _keyFadeOutDuration = 'fade_out_duration';
  static const _keyFadeInDuration = 'fade_in_duration';
  static const _keyDelayDuration = 'delay_duration';
  static const _keyQuickActionConfig = 'quick_action_config';
  static const _keyAudioShareMode = 'audio_share_mode';
  static const _keyAutoBackupFrequencyHours = 'auto_backup_frequency_hours';
  static const _keyAutoBackupDeleteAfterDays = 'auto_backup_delete_after_days';
  static const _keyPreventDuplicateTracks = 'prevent_duplicate_tracks';
  static const _keyPreventMergedDuplicates = 'prevent_merged_duplicates';
  static const _keyExtractFeatArtists = 'extract_feat_artists';
  static const _keyMinimumFileSizeBytes = 'minimum_file_size_bytes';
  static const _keyMinimumTrackDurationMs = 'minimum_track_duration_ms';
  static const _keyIncludeVideos = 'include_videos';
  static const _keyPlayFadeDuration = 'play_fade_duration';
  static const _keyPauseFadeDuration = 'pause_fade_duration';
  static const _keyKeepScreenAwakeOnLyrics = 'keep_screen_awake_on_lyrics';
  static const _keyDesktopSidebarEnabled = 'desktop_sidebar_enabled';
  static const _keyPlayerSwipeChangesPane = 'player_swipe_changes_pane';
  static const _keyCoverSizingMode = 'cover_sizing_mode';
  static const _keyBeatReactiveCoverEnabled = 'beat_reactive_cover_enabled';
  static const _keyBeatReactiveParticlesEnabled =
      'beat_reactive_particles_enabled';
  static const _keyCoverMotionIntensity = 'cover_motion_intensity';
  static const _keyParticleMotionIntensity = 'particle_motion_intensity';
  static const _keyCoverMotionCustomIntensity = 'cover_motion_custom_intensity';
  static const _keyParticleMotionCustomIntensity =
      'particle_motion_custom_intensity';
  static const _keyPlayerMotionLatencyMs = 'player_motion_latency_ms';
  static const _keyShowQuickPicks = 'show_quick_picks';
  static const _keyShowRecentQueues = 'show_recent_queues';
  static const _keyShowForYou = 'show_for_you';
  static const _keyYoutubeEnabled = 'youtube_enabled';
  static const _keyLyricsTargetLanguage = 'lyrics_target_language';
  static const _keyLyricsAutoTranslate = 'lyrics_auto_translate';
  static const _keyLyricsTranslationMode = 'lyrics_translation_mode';
  static const _keyLyricsSimulatedRichSyncEnabled =
      'lyrics_simulated_rich_sync_enabled';
  static const _keyLyricsTimingOffsetSeconds = 'lyrics_timing_offset_seconds';
  static const String _keyAutoSyncEnabled = 'auto_sync_enabled';
  static const String _keySyncSettingsEnabled = 'sync_settings_enabled';
  static const String _keyAppIconStyle = 'app_icon_style';
  static const String _keyCurvedScrollbarEnabled = 'curved_scrollbar_enabled';
  static const String _keyScrollbarCornerRadius = 'scrollbar_corner_radius';
  static const String _keyBottomNavCornerStyle = 'bottom_nav_corner_style';
  static const String _keyBottomNavCornerRadius = 'bottom_nav_corner_radius';
  static const String _keyFullBleedDesignEnabled = 'full_bleed_design_enabled';
  static const String _keySpinArtworkWhilePlaying =
      'spin_artwork_while_playing';
  static const double maxDelayDuration = 12.0;
  static const int minMotionLatencyMs = -200;
  static const int maxMotionLatencyMs = 500;

  @override
  SettingsState build() {
    _loadSettings();
    return SettingsState();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final sortOrderIndex = prefs.getInt(_keySortOrder);
    final coverSizingModeIndex = prefs.getInt(_keyCoverSizingMode);
    final oldIntensityIndex = prefs.getInt('player_motion_intensity');
    final oldCustomIntensity =
        prefs.getDouble('player_motion_custom_intensity');

    // Migrate from old combined keys if present
    PlayerMotionIntensity coverIntensity;
    PlayerMotionIntensity particleIntensity;
    double coverCustom;
    double particleCustom;
    if (prefs.containsKey('player_motion_intensity') &&
        !prefs.containsKey(_keyCoverMotionIntensity)) {
      final i = oldIntensityIndex != null &&
              oldIntensityIndex >= 0 &&
              oldIntensityIndex < PlayerMotionIntensity.values.length
          ? PlayerMotionIntensity.values[oldIntensityIndex]
          : PlayerMotionIntensity.subtle;
      coverIntensity = i;
      particleIntensity = i;
      coverCustom = (oldCustomIntensity ?? 0.5).clamp(0.0, 1.0);
      particleCustom = (oldCustomIntensity ?? 0.5).clamp(0.0, 1.0);
    } else {
      final coverIdx = prefs.getInt(_keyCoverMotionIntensity);
      final particleIdx = prefs.getInt(_keyParticleMotionIntensity);
      coverIntensity = coverIdx != null &&
              coverIdx >= 0 &&
              coverIdx < PlayerMotionIntensity.values.length
          ? PlayerMotionIntensity.values[coverIdx]
          : PlayerMotionIntensity.subtle;
      particleIntensity = particleIdx != null &&
              particleIdx >= 0 &&
              particleIdx < PlayerMotionIntensity.values.length
          ? PlayerMotionIntensity.values[particleIdx]
          : PlayerMotionIntensity.bold;
      coverCustom = (prefs.getDouble(_keyCoverMotionCustomIntensity) ?? 0.5)
          .clamp(0.0, 1.0);
      particleCustom =
          (prefs.getDouble(_keyParticleMotionCustomIntensity) ?? 0.5)
              .clamp(0.0, 1.0);
    }

    final bottomNavCornerRadius = prefs.get(_keyBottomNavCornerRadius);
    state = SettingsState(
      visualizerMode: _readVisualizerMode(prefs),
      autoHideBottomBarOnScroll:
          prefs.getBool(_keyAutoHideBottomBarOnScroll) ?? true,
      autoPauseOnVolumeZero: prefs.getBool(_keyAutoPauseOnVolumeZero) ?? true,
      autoResumeOnVolumeRestore:
          prefs.getBool(_keyAutoResumeOnVolumeRestore) ?? true,
      sortOrder: sortOrderIndex != null
          ? SongSortOrder.values[sortOrderIndex]
          : SongSortOrder.title,
      showSongDuration: prefs.getBool(_keyShowSongDuration) ?? false,
      animatedSoundWaveEnabled:
          prefs.getBool(_keyAnimatedSoundWaveEnabled) ?? true,
      progressBarType: _loadProgressBarType(prefs),
      waveformHapticsEnabled: prefs.getBool(_keyWaveformHapticsEnabled) ?? true,
      fadeOutDuration: prefs.getDouble(_keyFadeOutDuration) ?? 0.0,
      fadeInDuration: prefs.getDouble(_keyFadeInDuration) ?? 0.0,
      delayDuration: prefs.getDouble(_keyDelayDuration) ?? 0.0,
      quickActionConfig: QuickActionConfig.fromJsonString(
          prefs.getString(_keyQuickActionConfig) ?? ''),
      autoBackupFrequencyHours: prefs.getInt(_keyAutoBackupFrequencyHours) ?? 0,
      autoBackupDeleteAfterDays:
          prefs.getInt(_keyAutoBackupDeleteAfterDays) ?? 0,
      preventDuplicateTracks: prefs.getBool(_keyPreventDuplicateTracks) ?? true,
      preventMergedDuplicates:
          prefs.getBool(_keyPreventMergedDuplicates) ?? true,
      extractFeatArtists: prefs.getBool(_keyExtractFeatArtists) ?? false,
      minimumFileSizeBytes: prefs.getInt(_keyMinimumFileSizeBytes) ?? 102400,
      minimumTrackDurationMs: prefs.getInt(_keyMinimumTrackDurationMs) ?? 10000,
      includeVideos: prefs.getBool(_keyIncludeVideos) ?? true,
      playFadeDuration: prefs.getDouble(_keyPlayFadeDuration) ?? 0.3,
      pauseFadeDuration: prefs.getDouble(_keyPauseFadeDuration) ?? 0.3,
      keepScreenAwakeOnLyrics:
          prefs.getBool(_keyKeepScreenAwakeOnLyrics) ?? true,
      desktopSidebarEnabled: prefs.getBool(_keyDesktopSidebarEnabled) ?? true,
      playerSwipeChangesPane: prefs.getBool(_keyPlayerSwipeChangesPane) ?? true,
      coverSizingMode: coverSizingModeIndex != null &&
              coverSizingModeIndex >= 0 &&
              coverSizingModeIndex < PlayerCoverSizingMode.values.length
          ? PlayerCoverSizingMode.values[coverSizingModeIndex]
          : PlayerCoverSizingMode.autoFit,
      beatReactiveCoverEnabled:
          prefs.getBool(_keyBeatReactiveCoverEnabled) ?? true,
      beatReactiveParticlesEnabled:
          prefs.getBool(_keyBeatReactiveParticlesEnabled) ?? true,
      coverMotionIntensity: coverIntensity,
      particleMotionIntensity: particleIntensity,
      coverMotionCustomIntensity: coverCustom,
      particleMotionCustomIntensity: particleCustom,
      playerMotionLatencyMs:
          (prefs.getInt(_keyPlayerMotionLatencyMs) ?? 80).clamp(-200, 500),
      showQuickPicks: prefs.getBool(_keyShowQuickPicks) ?? true,
      showRecentQueues: prefs.getBool(_keyShowRecentQueues) ?? true,
      showForYou: prefs.getBool(_keyShowForYou) ?? true,
      youtubeEnabled: prefs.getBool(_keyYoutubeEnabled) ?? true,
      lyricsTargetLanguage: prefs.getString(_keyLyricsTargetLanguage) ?? 'es',
      lyricsAutoTranslate: prefs.getBool(_keyLyricsAutoTranslate) ?? false,
      lyricsTranslationMode:
          prefs.getString(_keyLyricsTranslationMode) ?? 'subtext',
      lyricsSimulatedRichSyncEnabled:
          prefs.getBool(_keyLyricsSimulatedRichSyncEnabled) ?? false,
      lyricsTimingOffsetSeconds:
          (prefs.getDouble(_keyLyricsTimingOffsetSeconds) ?? 0)
              .clamp(-60.0, 60.0),
      autoSyncEnabled: prefs.getBool(_keyAutoSyncEnabled) ?? true,
      syncSettingsEnabled: prefs.getBool(_keySyncSettingsEnabled) ?? true,
      fullBleedDesignEnabled: prefs.getBool(_keyFullBleedDesignEnabled) ?? true,
      curvedScrollbarEnabled: prefs.getBool(_keyCurvedScrollbarEnabled) ?? true,
      scrollbarCornerRadius: ScrollbarCornerRadius.values.firstWhere(
        (radius) => radius.name == prefs.get(_keyScrollbarCornerRadius),
        orElse: () => ScrollbarCornerRadius.automatic,
      ),
      bottomNavCornerStyle: BottomNavCornerStyle.values.firstWhere(
        (style) => style.name == prefs.get(_keyBottomNavCornerStyle),
        orElse: () => BottomNavCornerStyle.standard,
      ),
      bottomNavCornerRadius: bottomNavCornerRadius is int
          ? bottomNavCornerRadius.clamp(
              0, SettingsState.maxBottomNavCornerRadius)
          : SettingsState.defaultBottomNavCornerRadius,
      appIconStyle: AppIconStyle.fromId(prefs.getString(_keyAppIconStyle)),
      audioShareMode: AudioShareMode.values.firstWhere(
        (mode) => mode.name == prefs.get(_keyAudioShareMode),
        orElse: () => AudioShareMode.ask,
      ),
      spinArtworkWhilePlaying:
          prefs.getBool(_keySpinArtworkWhilePlaying) ?? false,
    );
  }

  Future<void> setFadeOutDuration(double value) async {
    // If setting fade, disable gap
    if (value > 0) {
      await setDelayDuration(0.0);
    }
    state = state.copyWith(fadeOutDuration: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyFadeOutDuration, value);
  }

  Future<void> setLyricsTargetLanguage(String value) async {
    state = state.copyWith(lyricsTargetLanguage: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLyricsTargetLanguage, value);
  }

  Future<void> setLyricsAutoTranslate(bool value) async {
    state = state.copyWith(lyricsAutoTranslate: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyLyricsAutoTranslate, value);
  }

  Future<void> setLyricsTranslationMode(String value) async {
    state = state.copyWith(lyricsTranslationMode: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLyricsTranslationMode, value);
  }

  Future<void> setLyricsSimulatedRichSyncEnabled(bool enabled) async {
    state = state.copyWith(lyricsSimulatedRichSyncEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyLyricsSimulatedRichSyncEnabled, enabled);
  }

  Future<void> setLyricsTimingOffsetSeconds(double value) async {
    final clamped = value.clamp(-60.0, 60.0);
    state = state.copyWith(lyricsTimingOffsetSeconds: clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyLyricsTimingOffsetSeconds, clamped);
  }

  Future<void> setFadeInDuration(double value) async {
    // If setting fade, disable gap
    if (value > 0) {
      await setDelayDuration(0.0);
    }
    state = state.copyWith(fadeInDuration: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyFadeInDuration, value);
  }

  Future<void> setDelayDuration(double value) async {
    final clampedValue = value.clamp(0.0, maxDelayDuration);

    // If setting gap, disable fade
    if (clampedValue > 0) {
      await _disableFadeWithoutNotification();
    }

    state = state.copyWith(delayDuration: clampedValue);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyDelayDuration, clampedValue);
  }

  Future<void> _disableFadeWithoutNotification() async {
    state = state.copyWith(fadeOutDuration: 0.0, fadeInDuration: 0.0);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyFadeOutDuration, 0.0);
    await prefs.setDouble(_keyFadeInDuration, 0.0);
  }

  Future<void> setShowSongDuration(bool show) async {
    state = state.copyWith(showSongDuration: show);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowSongDuration, show);
  }

  Future<void> setSortOrder(SongSortOrder order) async {
    state = state.copyWith(sortOrder: order);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keySortOrder, order.index);
  }

  Future<void> setVisualizerMode(VisualizerMode mode) async {
    state = state.copyWith(visualizerMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyVisualizerMode, mode.index);
  }

  /// The visualiser was a bool switch before it grew a synced mode. Anyone who
  /// had it off stays off; everyone else lands on synced, which is what the
  /// switch was promising in the first place.
  static VisualizerMode _readVisualizerMode(SharedPreferences prefs) {
    final index = prefs.getInt(_keyVisualizerMode);
    if (index != null && index >= 0 && index < VisualizerMode.values.length) {
      return VisualizerMode.values[index];
    }
    final legacy = prefs.getBool(_keyVisualizerEnabled);
    if (legacy == false) return VisualizerMode.off;
    return VisualizerMode.synced;
  }

  Future<void> setAutoHideBottomBarOnScroll(bool enabled) async {
    state = state.copyWith(autoHideBottomBarOnScroll: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoHideBottomBarOnScroll, enabled);
  }

  Future<void> setAutoPauseOnVolumeZero(bool enabled) async {
    state = state.copyWith(autoPauseOnVolumeZero: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoPauseOnVolumeZero, enabled);
  }

  Future<void> setAutoResumeOnVolumeRestore(bool enabled) async {
    state = state.copyWith(autoResumeOnVolumeRestore: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoResumeOnVolumeRestore, enabled);
  }

  Future<void> setAnimatedSoundWaveEnabled(bool enabled) async {
    state = state.copyWith(animatedSoundWaveEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAnimatedSoundWaveEnabled, enabled);
  }

  Future<void> setProgressBarType(ProgressBarType type) async {
    state = state.copyWith(progressBarType: type);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyProgressBarType, type.index);
    await prefs.setBool(_keyShowWaveform, type != ProgressBarType.basic);
  }

  Future<void> setShowWaveform(bool enabled) async {
    await setProgressBarType(
      enabled ? ProgressBarType.reactive : ProgressBarType.basic,
    );
  }

  static ProgressBarType _loadProgressBarType(SharedPreferences prefs) {
    final index = prefs.getInt(_keyProgressBarType);
    if (index != null && index >= 0 && index < ProgressBarType.values.length) {
      return ProgressBarType.values[index];
    }
    final name = prefs.getString(_keyProgressBarType);
    if (name != null) {
      for (final type in ProgressBarType.values) {
        if (type.name == name) return type;
      }
    }
    final showWaveform = prefs.getBool(_keyShowWaveform);
    if (showWaveform != null) {
      return showWaveform ? ProgressBarType.reactive : ProgressBarType.basic;
    }
    return ProgressBarType.reactive;
  }

  Future<void> setWaveformHapticsEnabled(bool enabled) async {
    state = state.copyWith(waveformHapticsEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyWaveformHapticsEnabled, enabled);
  }

  Future<void> setQuickActionConfig(QuickActionConfig config) async {
    state = state.copyWith(quickActionConfig: config);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyQuickActionConfig, config.toJsonString());
  }

  Future<void> setAutoBackupFrequencyHours(int hours) async {
    state = state.copyWith(autoBackupFrequencyHours: hours);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyAutoBackupFrequencyHours, hours);
  }

  Future<void> setAutoBackupDeleteAfterDays(int days) async {
    state = state.copyWith(autoBackupDeleteAfterDays: days);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyAutoBackupDeleteAfterDays, days);
  }

  Future<void> setPreventDuplicateTracks(bool enabled) async {
    state = state.copyWith(preventDuplicateTracks: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyPreventDuplicateTracks, enabled);
  }

  Future<void> setPreventMergedDuplicates(bool enabled) async {
    state = state.copyWith(preventMergedDuplicates: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyPreventMergedDuplicates, enabled);
  }

  Future<void> setExtractFeatArtists(bool enabled) async {
    state = state.copyWith(extractFeatArtists: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyExtractFeatArtists, enabled);
  }

  Future<void> setMinimumFileSizeBytes(int bytes) async {
    state = state.copyWith(minimumFileSizeBytes: bytes);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyMinimumFileSizeBytes, bytes);
  }

  Future<void> setMinimumTrackDurationMs(int ms) async {
    state = state.copyWith(minimumTrackDurationMs: ms);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyMinimumTrackDurationMs, ms);
  }

  Future<void> setIncludeVideos(bool enabled) async {
    state = state.copyWith(includeVideos: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyIncludeVideos, enabled);
  }

  Future<void> setPlayFadeDuration(double value) async {
    state = state.copyWith(playFadeDuration: value.clamp(0.0, 1.0));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyPlayFadeDuration, value.clamp(0.0, 1.0));
  }

  Future<void> setPauseFadeDuration(double value) async {
    state = state.copyWith(pauseFadeDuration: value.clamp(0.0, 1.0));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyPauseFadeDuration, value.clamp(0.0, 1.0));
  }

  Future<void> setDesktopSidebarEnabled(bool enabled) async {
    state = state.copyWith(desktopSidebarEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyDesktopSidebarEnabled, enabled);
  }

  Future<void> setPlayerSwipeChangesPane(bool enabled) async {
    state = state.copyWith(playerSwipeChangesPane: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyPlayerSwipeChangesPane, enabled);
  }

  Future<void> setKeepScreenAwakeOnLyrics(bool enabled) async {
    state = state.copyWith(keepScreenAwakeOnLyrics: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyKeepScreenAwakeOnLyrics, enabled);
  }

  Future<void> setCoverSizingMode(PlayerCoverSizingMode mode) async {
    state = state.copyWith(coverSizingMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyCoverSizingMode, mode.index);
  }

  Future<void> setBeatReactiveCoverEnabled(bool enabled) async {
    state = state.copyWith(beatReactiveCoverEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyBeatReactiveCoverEnabled, enabled);
  }

  Future<void> setBeatReactiveParticlesEnabled(bool enabled) async {
    state = state.copyWith(beatReactiveParticlesEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyBeatReactiveParticlesEnabled, enabled);
  }

  Future<void> setCoverMotionIntensity(PlayerMotionIntensity value) async {
    state = state.copyWith(coverMotionIntensity: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyCoverMotionIntensity, value.index);
  }

  Future<void> setParticleMotionIntensity(PlayerMotionIntensity value) async {
    state = state.copyWith(particleMotionIntensity: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyParticleMotionIntensity, value.index);
  }

  Future<void> setCoverMotionCustomIntensity(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    state = state.copyWith(coverMotionCustomIntensity: clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyCoverMotionCustomIntensity, clamped);
  }

  Future<void> setParticleMotionCustomIntensity(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    state = state.copyWith(particleMotionCustomIntensity: clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyParticleMotionCustomIntensity, clamped);
  }

  /// Visual offset compensating audio output latency, in milliseconds.
  /// Bluetooth commonly needs 150-250ms where wired needs almost none, so this
  /// has to be adjustable rather than a build-time constant.
  Future<void> setPlayerMotionLatencyMs(int value) async {
    final clamped = value.clamp(minMotionLatencyMs, maxMotionLatencyMs);
    state = state.copyWith(playerMotionLatencyMs: clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyPlayerMotionLatencyMs, clamped);
  }

  Future<void> setShowQuickPicks(bool show) async {
    state = state.copyWith(showQuickPicks: show);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowQuickPicks, show);
  }

  Future<void> setShowRecentQueues(bool show) async {
    state = state.copyWith(showRecentQueues: show);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowRecentQueues, show);
  }

  Future<void> setShowForYou(bool show) async {
    state = state.copyWith(showForYou: show);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowForYou, show);
  }

  Future<void> setYoutubeEnabled(bool enabled) async {
    state = state.copyWith(youtubeEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyYoutubeEnabled, enabled);
  }

  Future<void> setAutoSyncEnabled(bool enabled) async {
    state = state.copyWith(autoSyncEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoSyncEnabled, enabled);
  }

  Future<void> setSyncSettingsEnabled(bool enabled) async {
    state = state.copyWith(syncSettingsEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySyncSettingsEnabled, enabled);
  }

  Future<void> setAppIconStyle(AppIconStyle style) async {
    state = state.copyWith(appIconStyle: style);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAppIconStyle, style.id);
    await AppIconService.apply(style);
  }

  Future<void> setCurvedScrollbarEnabled(bool enabled) async {
    state = state.copyWith(curvedScrollbarEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyCurvedScrollbarEnabled, enabled);
  }

  Future<void> setScrollbarCornerRadius(ScrollbarCornerRadius radius) async {
    state = state.copyWith(scrollbarCornerRadius: radius);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyScrollbarCornerRadius, radius.name);
  }

  Future<void> setBottomNavCornerStyle(BottomNavCornerStyle style) async {
    state = state.copyWith(bottomNavCornerStyle: style);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyBottomNavCornerStyle, style.name);
  }

  Future<void> setBottomNavCornerRadius(int radius) async {
    final clamped = radius.clamp(0, SettingsState.maxBottomNavCornerRadius);
    state = state.copyWith(bottomNavCornerRadius: clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyBottomNavCornerRadius, clamped);
  }

  Future<void> setFullBleedDesignEnabled(bool enabled) async {
    state = state.copyWith(fullBleedDesignEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyFullBleedDesignEnabled, enabled);
  }

  Future<void> setAudioShareMode(AudioShareMode mode) async {
    state = state.copyWith(audioShareMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAudioShareMode, mode.name);
  }

  Future<void> setSpinArtworkWhilePlaying(bool enabled) async {
    state = state.copyWith(spinArtworkWhilePlaying: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySpinArtworkWhilePlaying, enabled);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, SettingsState>(
  SettingsNotifier.new,
);
