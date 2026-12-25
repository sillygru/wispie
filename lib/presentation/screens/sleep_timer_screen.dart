import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../../providers/providers.dart';
import '../../services/sleep_timer_service.dart';
import '../components/app_feedback.dart';
import '../components/app_icon.dart';
import '../components/app_list_row.dart';
import '../components/app_screen_header.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import '../components/app_settings.dart';
import '../widgets/album_art_image.dart';

/// Arms and configures the sleep timer.
///
/// Split out of the drawer file so the navigation widget only navigates.
class SleepTimerScreen extends ConsumerStatefulWidget {
  const SleepTimerScreen({super.key});

  @override
  ConsumerState<SleepTimerScreen> createState() => _SleepTimerScreenState();
}

class _SleepTimerScreenState extends ConsumerState<SleepTimerScreen> {
  SleepTimerMode _mode = SleepTimerMode.playForTime;
  int _minutes = 30;
  int _tracks = 5;
  bool _letCurrentFinish = true;

  static const int _minuteStep = 5;
  static const int _maxMinutes = 120;
  static const int _maxTracks = 40;

  @override
  Widget build(BuildContext context) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final currentSong = audioManager.currentSongNotifier.value;

    return Scaffold(
      appBar: AppTopBar(title: context.l10n.sleepTimerTitle),
      // The timer can also end on its own, so the active state comes from the
      // service rather than from this screen's local setState calls.
      body: ListenableBuilder(
        listenable: SleepTimerService.instance,
        builder: (context, _) => AppSettingsList(
          children: [
            AppSettingsGroup(
              label: context.l10n.sleepTimerModeLabel,
              children: _modeRows(),
            ),
            const SizedBox(height: AppTokens.s4),
            if (_mode == SleepTimerMode.playForTime ||
                _mode == SleepTimerMode.loopCurrent) ...[
              AppSettingsSlider(
                title: context.l10n.sleepTimerDurationLabel,
                valueLabel: context.l10n.settingsDurationMinutes(_minutes),
                value: _minutes.toDouble(),
                min: _minuteStep.toDouble(),
                max: _maxMinutes.toDouble(),
                divisions: _maxMinutes ~/ _minuteStep - 1,
                onChanged: (value) => setState(() => _minutes = value.round()),
              ),
              _buildFinishToggle(),
            ],
            if (_mode == SleepTimerMode.stopAfterTracks)
              AppSettingsSlider(
                title: context.l10n.sleepTimerTracksLabel,
                valueLabel: context.l10n.libraryTrackCount(_tracks),
                value: _tracks.toDouble(),
                min: 1,
                max: _maxTracks.toDouble(),
                divisions: _maxTracks - 1,
                onChanged: (value) => setState(() => _tracks = value.round()),
              ),
            if (_mode == SleepTimerMode.stopAfterCurrent)
              _buildCurrentSongInfo(currentSong),
            const SizedBox(height: AppTokens.s5),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s3),
              child: _buildActionButtons(),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _modeRows() {
    final l10n = context.l10n;
    final modes = [
      (
        SleepTimerMode.loopCurrent,
        AppIcons.repeatOne,
        l10n.sleepTimerLoopTitle,
        l10n.sleepTimerLoopSubtitle
      ),
      (
        SleepTimerMode.playForTime,
        AppIcons.timer,
        l10n.sleepTimerPlayForTimeTitle,
        l10n.sleepTimerPlayForTimeSubtitle
      ),
      (
        SleepTimerMode.stopAfterCurrent,
        AppIcons.stop,
        l10n.sleepTimerStopAfterCurrentTitle,
        l10n.sleepTimerStopAfterCurrentSubtitle
      ),
      (
        SleepTimerMode.stopAfterTracks,
        AppIcons.playlist,
        l10n.sleepTimerStopAfterTracksTitle,
        l10n.sleepTimerStopAfterTracksSubtitle
      ),
    ];

    return [
      for (final (modeValue, icon, title, subtitle) in modes)
        Semantics(
          selected: _mode == modeValue,
          child: AppListRow(
            title: title,
            subtitle: subtitle,
            leading: AppRowIcon(icon: icon),
            onTap: () => setState(() => _mode = modeValue),
            trailing: _mode == modeValue ? const AppIcon(AppIcons.tick) : null,
          ),
        ),
    ];
  }

  Widget _buildCurrentSongInfo(Song? song) => AppListRow(
        leading: song == null
            ? const AppRowIcon(icon: AppIcons.error, color: AppTokens.danger)
            : AppRowArt(
                child: AlbumArtImage(
                  url: song.coverUrl ?? '',
                  filename: song.filename,
                  width: AppTokens.artSize,
                  height: AppTokens.artSize,
                ),
              ),
        title: song?.title ?? context.l10n.sleepTimerNoSong,
        subtitle: song?.artist,
      );

  Widget _buildFinishToggle() => AppListRow(
        title: context.l10n.sleepTimerLetFinishTitle,
        subtitle: _letCurrentFinish
            ? context.l10n.sleepTimerLetFinishSubtitle
            : context.l10n.sleepTimerStopImmediatelySubtitle,
        onTap: () => setState(() => _letCurrentFinish = !_letCurrentFinish),
        trailing: Switch(
          value: _letCurrentFinish,
          onChanged: (value) => setState(() => _letCurrentFinish = value),
        ),
      );

  Widget _buildActionButtons() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          onPressed: _startTimer,
          child: Text(context.l10n.sleepTimerStart),
        ),
        if (SleepTimerService.instance.isActive) ...[
          const SizedBox(height: AppTokens.s3),
          FilledButton(
            onPressed: () {
              SleepTimerService.instance.cancel();
              setState(() {});
              appSnack(context, context.l10n.sleepTimerCancelled);
            },
            style: AppTokens.tonalButton,
            child: Text(context.l10n.sleepTimerCancelActive),
          ),
        ],
      ],
    );
  }

  void _startTimer() {
    final audioManager = ref.read(audioPlayerManagerProvider);

    SleepTimerService.instance.start(
      mode: _mode,
      minutes: _minutes,
      tracks: _tracks,
      letCurrentFinish: _letCurrentFinish,
      audioManager: audioManager,
      onComplete: () {
        if (mounted) {
          appSnack(
            context,
            context.l10n.sleepTimerFinished,
            tone: AppTone.success,
          );
        }
      },
    );

    Navigator.pop(context);
    appSnack(context, _getTimerConfirmationMessage(), tone: AppTone.success);
  }

  String _getTimerConfirmationMessage() {
    final l10n = context.l10n;
    switch (_mode) {
      case SleepTimerMode.loopCurrent:
        return l10n.sleepTimerLoopingFor(_minutes);
      case SleepTimerMode.playForTime:
        return l10n.sleepTimerStopIn(_minutes);
      case SleepTimerMode.stopAfterCurrent:
        return l10n.sleepTimerStopAfterCurrent;
      case SleepTimerMode.stopAfterTracks:
        return l10n.sleepTimerStopAfterTracks(_tracks);
    }
  }
}
