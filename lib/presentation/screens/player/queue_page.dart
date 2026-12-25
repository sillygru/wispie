import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../models/queue_item.dart';
import '../../../models/song.dart';
import '../../../providers/providers.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/ui_position_source.dart';
import '../../components/app_icon.dart';
import '../../components/heading_tabs.dart';
import '../../motion/motion.dart';
import '../../tokens/app_icons.dart';
import '../../tokens/player_tokens.dart';
import '../../widgets/audio_visualizer.dart';
import '../../widgets/duration_display.dart' show DurationFormatter;
import 'queue_actions.dart';
import 'queue_pane.dart';
import '../../tokens/app_tokens.dart';
import '../../components/app_sheet.dart';

/// What the queue holds after the playing song: the next one, and how many.
class QueueAhead extends ConsumerWidget {
  final Widget Function(BuildContext context, Song? next, int count) builder;

  const QueueAhead({super.key, required this.builder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(audioPlayerManagerProvider);
    return ValueListenableBuilder<List<QueueItem>>(
      valueListenable: manager.queueNotifier,
      builder: (context, queue, _) => StreamBuilder<int?>(
        stream: manager.settledCurrentIndexStream,
        initialData: manager.player.currentIndex,
        builder: (context, snapshot) {
          final int next = (snapshot.data ?? -1) + 1;
          final bool any = next < queue.length;
          return builder(
            context,
            any ? queue[next].song : null,
            any ? queue.length - next : 0,
          );
        },
      ),
    );
  }
}

/// Top of the queue page: back, its name, and what can be done with all of it.
class QueuePageBar extends ConsumerWidget {
  final VoidCallback onBack;

  const QueuePageBar({super.key, required this.onBack});

  void _showOptions(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    showAppSheet<void>(
      context,
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetAction(
            icon: AppIcons.playlistAdd,
            label: l10n.queueSaveAsPlaylist,
            onTap: () {
              Navigator.pop(sheetContext);
              saveQueueAsPlaylist(context, ref);
            },
          ),
          AppSheetAction(
            icon: AppIcons.shuffle,
            label: l10n.queueShuffleUpcomingTooltip,
            onTap: () {
              Navigator.pop(sheetContext);
              MotionHaptics.selection();
              ref.read(audioPlayerManagerProvider).shuffleUpcoming();
            },
          ),
          AppSheetAction(
            icon: AppIcons.delete,
            label: l10n.queueClearUpcomingTooltip,
            isDanger: true,
            onTap: () {
              Navigator.pop(sheetContext);
              confirmClearUpcoming(context, ref);
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PlayerTokens.s2),
      child: Row(
        children: [
          IconButton(
            tooltip: l10n.playerBackToPlayer,
            icon: const AppIcon(AppIcons.arrowBack, size: 26),
            color: AppTokens.fgPrimary,
            onPressed: onBack,
          ),
          Expanded(
            child: Text(
              l10n.playerPaneQueue,
              textAlign: TextAlign.center,
              style: PlayerTokens.trackTitle(context),
            ),
          ),
          IconButton(
            tooltip: l10n.playerQueueOptions,
            icon: const AppIcon(AppIcons.more, size: 26),
            color: AppTokens.fgPrimary,
            onPressed: () => _showOptions(context, ref),
          ),
        ],
      ),
    );
  }
}

/// The list below the playing song, with its heading.
class QueuePageList extends StatefulWidget {
  final Color accent;

  /// 0 is up next, 1 the history.
  final ValueNotifier<int> tab;
  final ValueListenable<bool> paneVisible;

  const QueuePageList({
    super.key,
    required this.accent,
    required this.tab,
    required this.paneVisible,
  });

  @override
  State<QueuePageList> createState() => _QueuePageListState();
}

class _QueuePageListState extends State<QueuePageList> {
  late final ValueNotifier<double> _position =
      ValueNotifier(widget.tab.value.toDouble());

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PlayerTokens.gutter),
          child: ValueListenableBuilder<int>(
            valueListenable: widget.tab,
            builder: (context, tab, _) => Row(
              children: [
                Expanded(
                  child: HeadingTabs(
                    labels: [l10n.queueTabUpNext, l10n.queueTabHistory],
                    selected: tab,
                    position: _position,
                    onSelected: (index) => widget.tab.value = index,
                  ),
                ),
                if (tab == 0)
                  QueueAhead(
                    builder: (context, _, count) => Text(
                      l10n.queueSongCount(count),
                      style: PlayerTokens.sectionLabel(context),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: QueuePane(
            accent: widget.accent,
            tab: widget.tab,
            tabPosition: _position,
            paneVisible: widget.paneVisible,
          ),
        ),
      ],
    );
  }
}

/// How long the playing song still has to go, beside its beating bars.
class QueueTimeLeft extends ConsumerWidget {
  final Color accent;
  final ValueListenable<bool> visible;

  const QueueTimeLeft({super.key, required this.accent, required this.visible});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(audioPlayerManagerProvider);
    final player = manager.player;
    final mode = ref.watch(settingsProvider.select((s) => s.visualizerMode));
    final TextStyle style = PlayerTokens.trackSubtitle(context).copyWith(
      color: AppTokens.fgPrimary,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListenableBuilder(
          listenable: Listenable.merge([manager.playingNotifier, visible]),
          builder: (context, _) => AudioVisualizer(
            width: 16,
            height: 16,
            color: accent,
            mode: mode,
            isPlaying: manager.playingNotifier.value && visible.value,
          ),
        ),
        const SizedBox(width: PlayerTokens.s2),
        ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (context, shown, _) => StreamBuilder<Duration>(
            // The playhead is only followed while someone can read it.
            stream: shown ? player.uiPositionStream : null,
            initialData: player.position,
            builder: (context, snapshot) {
              final Duration total = player.duration ??
                  manager.currentSongNotifier.value?.duration ??
                  Duration.zero;
              final Duration left = total - (snapshot.data ?? Duration.zero);
              return Text(
                context.l10n.playerTimeLeft(
                  DurationFormatter.clock(
                    left.isNegative ? Duration.zero : left,
                  ),
                ),
                style: style,
              );
            },
          ),
        ),
      ],
    );
  }
}
