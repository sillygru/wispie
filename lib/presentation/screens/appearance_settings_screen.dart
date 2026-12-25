import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/locale_provider.dart';
import '../components/ambient_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/song.dart';
import '../../providers/settings_provider.dart';
import '../../services/app_icon_service.dart';
import '../components/app_screen_header.dart';
import '../components/app_settings.dart';
import '../routes/app_page_route.dart';
import '../utils/wide_layout.dart';
import 'app_icon_settings_screen.dart';
import 'beat_sync_calibration_screen.dart';
import '../tokens/app_icons.dart';

class AppearanceSettingsScreen extends ConsumerStatefulWidget {
  /// Row to reveal when opened from settings search.
  final String? highlightId;

  /// When true, renders content only for the wide master-detail pane.
  final bool embedded;

  const AppearanceSettingsScreen(
      {super.key, this.highlightId, this.embedded = false});

  @override
  ConsumerState<AppearanceSettingsScreen> createState() =>
      _AppearanceSettingsScreenState();
}

class _AppearanceSettingsScreenState
    extends ConsumerState<AppearanceSettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = AppLocalizations.of(context);

    final content = AppSettingsList(
      highlightId: widget.highlightId,
      children: [
        AppSettingsGroup(
          label: l10n.appearanceGroupNowPlaying,
          children: [
            AppSettingsPicker<VisualizerMode>(
              icon: AppIcons.waves,
              searchId: 'appearance.visualizer',
              title: l10n.appearanceVisualizerTitle,
              subtitle: l10n.appearanceVisualizerSubtitle,
              value: settings.visualizerMode,
              onChanged: notifier.setVisualizerMode,
              options: [
                (VisualizerMode.off, l10n.setupOff),
                (VisualizerMode.classic, l10n.appearanceVisualizerClassic),
                (VisualizerMode.synced, l10n.appearanceVisualizerSynced),
              ],
            ),
            AppSettingsPicker<ProgressBarType>(
              icon: AppIcons.graphicEq,
              searchId: 'appearance.waveform',
              title: l10n.appearanceProgressBarTitle,
              subtitle: switch (settings.progressBarType) {
                ProgressBarType.basic => l10n.appearanceProgressBasicSubtitle,
                ProgressBarType.waveform =>
                  l10n.appearanceProgressWaveformSubtitle,
                ProgressBarType.reactive =>
                  l10n.appearanceProgressReactiveSubtitle,
              },
              value: settings.progressBarType,
              onChanged: notifier.setProgressBarType,
              options: [
                (ProgressBarType.basic, l10n.appearanceProgressStandard),
                (ProgressBarType.waveform, l10n.appearanceProgressWaveform),
                (
                  ProgressBarType.reactive,
                  l10n.appearanceProgressSoundReactive
                ),
              ],
            ),
            // Haptics have no effect on desktop hardware.
            if (!WideLayout.isWide(context) && settings.showWaveform)
              AppSettingsSwitch(
                icon: AppIcons.touchApp,
                searchId: 'appearance.waveform_haptics',
                title: l10n.appearanceHapticsTitle,
                subtitle: l10n.appearanceHapticsSubtitle,
                value: settings.waveformHapticsEnabled,
                onChanged: notifier.setWaveformHapticsEnabled,
              ),
            AppSettingsPicker<PlayerCoverSizingMode>(
              icon: AppIcons.photoSize,
              searchId: 'appearance.cover_sizing',
              title: l10n.appearanceCoverSizingTitle,
              subtitle: l10n.appearanceCoverSizingSubtitle,
              value: settings.coverSizingMode,
              onChanged: notifier.setCoverSizingMode,
              options: [
                (PlayerCoverSizingMode.autoFit, l10n.appearanceCoverAutoFit),
                (
                  PlayerCoverSizingMode.sourceAspect,
                  l10n.appearanceCoverSourceSize
                ),
              ],
            ),
            AppSettingsSwitch(
              icon: AppIcons.swapHoriz,
              searchId: 'appearance.player_swipe',
              title: l10n.appearancePlayerSwipeTitle,
              subtitle: l10n.appearancePlayerSwipeSubtitle,
              value: settings.playerSwipeChangesPane,
              onChanged: notifier.setPlayerSwipeChangesPane,
            ),
          ],
        ),
        AppSettingsGroup(
          label: l10n.appearanceGroupPlayerMotion,
          children: [
            AppSettingsSwitch(
              icon: AppIcons.album,
              searchId: 'appearance.beat_cover',
              title: l10n.appearanceBeatCoverTitle,
              subtitle: l10n.appearanceBeatCoverSubtitle,
              value: settings.beatReactiveCoverEnabled,
              onChanged: notifier.setBeatReactiveCoverEnabled,
            ),
            // Cover intensity — only visible when the cover toggle is on.
            if (settings.beatReactiveCoverEnabled)
              _MotionIntensityRow(
                id: 'appearance.cover_intensity',
                title: l10n.appearanceCoverIntensityTitle,
                subtitle: l10n.appearanceCoverIntensitySubtitle,
                intensity: settings.coverMotionIntensity,
                customIntensity: settings.coverMotionCustomIntensity,
                onIntensityChanged: notifier.setCoverMotionIntensity,
                onCustomChanged: notifier.setCoverMotionCustomIntensity,
              ),
            AppSettingsSwitch(
              icon: AppIcons.album,
              searchId: 'appearance.spin_artwork',
              title: l10n.appearanceSpinArtworkTitle,
              subtitle: l10n.appearanceSpinArtworkSubtitle,
              value: settings.spinArtworkWhilePlaying,
              onChanged: notifier.setSpinArtworkWhilePlaying,
            ),
            AppSettingsSwitch(
              icon: AppIcons.autoAwesome,
              searchId: 'appearance.beat_particles',
              title: l10n.appearanceParticlesTitle,
              subtitle: l10n.appearanceParticlesSubtitle,
              value: settings.beatReactiveParticlesEnabled,
              onChanged: notifier.setBeatReactiveParticlesEnabled,
            ),
            // Particle intensity — only visible when the particle toggle is on.
            if (settings.beatReactiveParticlesEnabled)
              _MotionIntensityRow(
                id: 'appearance.particle_intensity',
                title: l10n.appearanceParticleDensityTitle,
                subtitle: l10n.appearanceParticleDensitySubtitle,
                intensity: settings.particleMotionIntensity,
                customIntensity: settings.particleMotionCustomIntensity,
                onIntensityChanged: notifier.setParticleMotionIntensity,
                onCustomChanged: notifier.setParticleMotionCustomIntensity,
              ),
            // Output latency is a property of the listener's hardware, not the
            // app: Bluetooth typically runs 150-250ms behind wired. Without
            // this the pulse is permanently early on BT with no recourse.
            AppSettingsSlider(
              searchId: 'appearance.beat_offset',
              title: l10n.appearanceBeatOffsetTitle,
              valueLabel: settings.playerMotionLatencyMs == 0
                  ? l10n.setupOff
                  : l10n.appearanceBeatOffsetValue(
                      settings.playerMotionLatencyMs),
              value: settings.playerMotionLatencyMs.toDouble(),
              min: SettingsNotifier.minMotionLatencyMs.toDouble(),
              max: SettingsNotifier.maxMotionLatencyMs.toDouble(),
              divisions: (SettingsNotifier.maxMotionLatencyMs -
                      SettingsNotifier.minMotionLatencyMs) ~/
                  10,
              onChanged: (value) =>
                  notifier.setPlayerMotionLatencyMs(value.round()),
            ),
            AppSettingsTile(
              icon: AppIcons.syncAlt,
              searchId: 'appearance.beat_calibrate',
              title: l10n.appearanceCalibrateTitle,
              subtitle: l10n.appearanceCalibrateSubtitle,
              onTap: () => context.pushApp(const BeatSyncCalibrationScreen()),
            ),
          ],
        ),
        AppSettingsGroup(
          label: l10n.appearanceGroupNavigation,
          children: [
            AppSettingsPicker<BottomNavCornerStyle>(
              icon: AppIcons.home,
              searchId: 'appearance.bottom_nav_shape',
              title: l10n.appearanceBottomNavShapeTitle,
              value: settings.bottomNavCornerStyle,
              onChanged: notifier.setBottomNavCornerStyle,
              options: [
                for (final style in BottomNavCornerStyle.values)
                  (
                    style,
                    switch (style) {
                      BottomNavCornerStyle.standard =>
                        l10n.appearanceBottomNavShapeDefault,
                      BottomNavCornerStyle.screen =>
                        l10n.appearanceBottomNavShapeScreen,
                      BottomNavCornerStyle.custom =>
                        l10n.appearanceBottomNavShapeCustom,
                    }
                  ),
              ],
            ),
            if (settings.bottomNavCornerStyle == BottomNavCornerStyle.custom)
              AppSettingsSlider(
                title: l10n.appearanceBottomNavRadiusTitle,
                valueLabel: l10n.appearanceBottomNavRadiusValue(
                  settings.bottomNavCornerRadius,
                ),
                value: settings.bottomNavCornerRadius.toDouble(),
                min: 0,
                max: SettingsState.maxBottomNavCornerRadius.toDouble(),
                divisions: SettingsState.maxBottomNavCornerRadius,
                onChanged: (value) =>
                    notifier.setBottomNavCornerRadius(value.round()),
              ),
          ],
        ),
        AppSettingsGroup(
          label: l10n.appearanceGroupScrolling,
          children: [
            AppSettingsSwitch(
              icon: AppIcons.swapVert,
              searchId: 'appearance.curved_scrollbar',
              title: l10n.appearanceCurvedScrollbarTitle,
              subtitle: l10n.appearanceCurvedScrollbarSubtitle,
              value: settings.curvedScrollbarEnabled,
              onChanged: notifier.setCurvedScrollbarEnabled,
            ),
            AppSettingsPicker<ScrollbarCornerRadius>(
              icon: AppIcons.swapVert,
              searchId: 'appearance.scrollbar_radius',
              title: l10n.appearanceScrollbarRadiusTitle,
              value: settings.scrollbarCornerRadius,
              onChanged: settings.curvedScrollbarEnabled
                  ? notifier.setScrollbarCornerRadius
                  : null,
              options: [
                for (final radius in ScrollbarCornerRadius.values)
                  (
                    radius,
                    switch (radius.logicalPixels) {
                      null => l10n.appearanceScrollbarRadiusAutomatic,
                      0 => l10n.appearanceScrollbarRadiusSquare,
                      final pixels =>
                        l10n.appearanceScrollbarRadiusValue(pixels),
                    }
                  ),
              ],
            ),
          ],
        ),
        AppSettingsGroup(
          label: l10n.settingsLanguageTitle,
          children: [
            AppSettingsPicker<Locale?>(
              icon: AppIcons.translate,
              searchId: 'appearance.language',
              title: l10n.settingsLanguageTitle,
              value: ref.watch(localeProvider),
              onChanged: ref.read(localeProvider.notifier).setLocale,
              options: [
                (null, l10n.settingsLanguageSystem),
                for (final locale in selectableLocales)
                  (locale, languageDisplayName(locale)),
              ],
            ),
          ],
        ),
        if (AppIconService.supported)
          AppSettingsGroup(
            label: l10n.appearanceAppIcon,
            children: [
              AppSettingsTile(
                icon: AppIcons.album,
                searchId: 'appearance.app_icon',
                title: l10n.appearanceAppIcon,
                subtitle: settings.appIconStyle.label(l10n),
                onTap: () => context.pushApp(const AppIconSettingsScreen()),
              ),
            ],
          ),
      ],
    );
    if (widget.embedded) return content;
    return AmbientScaffold(
      appBar: AppTopBar(title: l10n.settingsPageAppearanceTitle),
      body: content,
    );
  }
}

String _customIntensityLabel(AppLocalizations l10n, double value) {
  if (value <= 0.125) return l10n.appearanceIntensityMin;
  if (value <= 0.375) return l10n.appearanceIntensitySubtle;
  if (value <= 0.625) return l10n.appearanceIntensityBalanced;
  if (value <= 0.875) return l10n.appearanceIntensityBold;
  return l10n.appearanceIntensityMax;
}

/// A single motion-intensity row: dropdown + optional custom slider.
class _MotionIntensityRow extends StatelessWidget {
  final String id;
  final String title;
  final String subtitle;
  final PlayerMotionIntensity intensity;
  final double customIntensity;
  final ValueChanged<PlayerMotionIntensity> onIntensityChanged;
  final ValueChanged<double> onCustomChanged;

  const _MotionIntensityRow({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.intensity,
    required this.customIntensity,
    required this.onIntensityChanged,
    required this.onCustomChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        AppSettingsPicker<PlayerMotionIntensity>(
          icon: AppIcons.tune,
          searchId: id,
          title: title,
          subtitle: subtitle,
          value: intensity,
          onChanged: onIntensityChanged,
          options: [
            (PlayerMotionIntensity.subtle, l10n.appearanceIntensitySubtle),
            (PlayerMotionIntensity.balanced, l10n.appearanceIntensityBalanced),
            (PlayerMotionIntensity.bold, l10n.appearanceIntensityBold),
            (PlayerMotionIntensity.custom, l10n.appearanceIntensityCustom),
          ],
        ),
        if (intensity == PlayerMotionIntensity.custom)
          AppSettingsSlider(
            title: l10n.appearanceIntensityCustom,
            valueLabel: _customIntensityLabel(l10n, customIntensity),
            value: customIntensity,
            min: 0,
            max: 1,
            divisions: 4,
            onChanged: onCustomChanged,
          ),
      ],
    );
  }
}
