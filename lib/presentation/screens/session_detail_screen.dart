import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../components/ambient_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/play_session.dart';
import '../../providers/providers.dart';
import '../player_panel/player_panel.dart';
import '../tokens/app_tokens.dart';
import '../components/app_feedback.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';
import '../../domain/models/play_source.dart';
import '../components/app_list_row.dart';
import '../components/app_screen_header.dart';
import '../widgets/album_art_image.dart';

class SessionDetailScreen extends ConsumerWidget {
  final PlaySession session;

  const SessionDetailScreen({
    super.key,
    required this.session,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = session.events ?? [];

    return AmbientScaffold(
      appBar: AppTopBar(title: context.l10n.sessionDetailTitle),
      body: Column(
        children: [
          _buildSessionHeader(context),
          Expanded(
            child: events.isEmpty
                ? AppEmptyState(
                    icon: AppIcons.musicOff,
                    title: context.l10n.sessionNoSongs,
                  )
                : _buildSongsList(ref, events),
          ),
          if (events.isNotEmpty) _buildRepeatQueueButton(context, ref, events),
        ],
      ),
    );
  }

  static String _clock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  Widget _buildSessionHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.gutter,
        AppTokens.s3,
        AppTokens.gutter,
        AppTokens.s4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(session.displayDate,
                    style: AppTokens.screenTitle(context)),
                const SizedBox(height: AppTokens.s1),
                Text(
                  '${context.l10n.sessionStartedAt(_clock(session.startDateTime))}, '
                  '${context.l10n.queueSongCount(session.songCount)}, '
                  '${session.formattedDuration}',
                  style: AppTokens.rowSubtitle(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSongsList(WidgetRef ref, List<SessionEvent> events) =>
      ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: AppListRow.bandMargin),
        itemCount: events.length,
        itemBuilder: (context, index) =>
            _buildSongItem(ref, events, context, events[index]),
      );

  Widget _buildSongItem(
    WidgetRef ref,
    List<SessionEvent> events,
    BuildContext context,
    SessionEvent event,
  ) {
    final song = event.song;
    final AppIconData statusIcon = event.isCompleted
        ? AppIcons.checkCircle
        : event.isSkipped
            ? AppIcons.skipNext
            : AppIcons.playCircle;

    return AppListRow(
      banded: true,
      onTap: song == null
          ? null
          : () {
              ref.read(audioPlayerManagerProvider).playSong(
                    song,
                    contextQueue: [
                      for (final e in events)
                        if (e.song case final played?) played,
                    ],
                    playlistId: session.id,
                    forceLinear: true,
                    origin: PlayOrigin.history,
                  );
              PlayerPanel.open(from: context);
            },
      leading: AppRowArt(
        child: AlbumArtImage(
          url: song?.coverUrl ?? '',
          filename: song?.filename,
          width: AppTokens.artSize,
          height: AppTokens.artSize,
          fit: BoxFit.cover,
        ),
      ),
      title: song?.title ?? _getFileNameWithoutExt(event.songFilename),
      titleMaxLines: 1,
      subtitle: song?.artist ?? context.l10n.metaUnknownArtist,
      subtitleMaxLines: 1,
      trailing: Padding(
        padding: const EdgeInsets.only(right: AppTokens.s2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${_clock(event.dateTime)}, '
              '${_formatDuration(context, event.durationPlayed)}',
              style: AppTokens.meta(context),
            ),
            const SizedBox(width: AppTokens.s2),
            AppIcon(
              statusIcon,
              size: AppTokens.iconSm,
              color: AppTokens.fgSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRepeatQueueButton(
    BuildContext context,
    WidgetRef ref,
    List<SessionEvent> events,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SafeArea(
        child: Column(
          children: [
            FilledButton.icon(
              onPressed: () =>
                  _repeatQueue(context, ref, events, whenSongEnds: false),
              icon: const AppIcon(AppIcons.repeat),
              label: Text(
                context.l10n.sessionRepeatNow,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 56),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () =>
                  _repeatQueue(context, ref, events, whenSongEnds: true),
              icon: const AppIcon(AppIcons.skipNext),
              label: Text(
                context.l10n.homePlayAfterCurrent,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppTokens.surface(2),
                foregroundColor: AppTokens.fgPrimary,
                minimumSize: const Size(double.infinity, 48),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _repeatQueue(
      BuildContext context, WidgetRef ref, List<SessionEvent> events,
      {bool whenSongEnds = false}) async {
    final songs =
        events.where((e) => e.song != null).map((e) => e.song!).toList();

    if (songs.isEmpty) {
      appSnack(context, context.l10n.sessionNoSongsAvailable);
      return;
    }

    final audioManager = ref.read(audioPlayerManagerProvider);

    if (whenSongEnds) {
      audioManager.setPendingQueueReplacement(songs, playlistId: session.id);
      if (!context.mounted) return;
      appSnack(
        context,
        context.l10n.sessionAfterCurrentSnack(songs.length),
        actionLabel: context.l10n.actionCancel,
        onAction: audioManager.cancelPendingQueueReplacement,
      );
      Navigator.pop(context);
      return;
    }

    await audioManager.replaceQueue(songs,
        playlistId: session.id,
        forceLinear: true,
        clearCurrentSong: true,
        origin: PlayOrigin.history);

    if (!context.mounted) return;

    appSnack(
      context,
      context.l10n.sessionPlayingSnack(songs.length),
      actionLabel: context.l10n.homeOpenPlayer,
      onAction: () => PlayerPanel.open(from: context),
    );

    Navigator.pop(context);
  }

  String _getFileNameWithoutExt(String filename) {
    final idx = filename.lastIndexOf('.');
    if (idx == -1) return filename;
    final name = filename.substring(0, idx);
    final sepIdx = name.lastIndexOf('/');
    if (sepIdx == -1) return name;
    return name.substring(sepIdx + 1);
  }

  String _formatDuration(BuildContext context, double seconds) {
    final mins = (seconds / 60).floor();
    final secs = (seconds % 60).floor();
    if (mins > 0) {
      return context.l10n.settingsDurationMinutesSeconds(mins, secs);
    }
    return context.l10n.playbackSecondsValue(secs.toString());
  }
}
