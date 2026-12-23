import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../l10n/app_localizations.dart';
import '../../../models/queue_item.dart';
import '../../../models/queue_snapshot.dart';
import '../../../models/song.dart';
import '../../../providers/providers.dart';
import '../../../providers/queue_history_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/audio_player_manager.dart';
import '../../../services/display_refresh_service.dart';
import '../../components/animated_removal.dart';
import '../../components/app_dialog.dart';
import '../../components/app_feedback.dart';
import '../../components/heading_tabs.dart';
import '../../components/player_glass_surface.dart';
import '../../components/player_section_header.dart';
import '../../components/player_track_row.dart';
import '../../components/progressive_edge_fade.dart';
import '../../components/queue_cover_mosaic.dart';
import '../../components/song_cover_anchor.dart';
import '../../components/swipe_action_row.dart';
import '../../motion/motion.dart';
import '../../tokens/app_tokens.dart';
import '../../tokens/player_tokens.dart';
import '../../utils/wide_layout.dart';
import '../../widgets/album_art_image.dart';
import '../../widgets/duration_display.dart' show DurationFormatter;
import '../../widgets/song_options_menu.dart';
import '../../../domain/models/play_source.dart';
import 'queue_actions.dart';

/// Right pane: the live queue, plus past queue snapshots. Content only — the
/// shell owns the backdrop, header, pill and transport dock. Do not add a
/// Scaffold, AppBar or background here.
class QueuePane extends ConsumerStatefulWidget {
  final Color accent;
  final bool initialShowHistory;

  /// Which list is open, where the page around the pane draws the tabs, the
  /// queue's actions and the playing song. Without it the pane draws its own.
  final ValueNotifier<bool>? history;

  /// Each time this turns true the list goes back to what is up next.
  final ValueListenable<bool>? paneVisible;

  const QueuePane({
    super.key,
    required this.accent,
    this.initialShowHistory = false,
    this.history,
    this.paneVisible,
  });

  @override
  ConsumerState<QueuePane> createState() => _QueuePaneState();
}

class _QueuePaneState extends ConsumerState<QueuePane>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  late final ValueNotifier<bool> _history =
      widget.history ?? ValueNotifier(widget.initialShowHistory);

  /// 1 = chrome (own tabs + summary row) shown, 0 = collapsed. Driven by
  /// scroll direction rather than offset, so a small scroll back up brings it
  /// straight back instead of only at the very top of the list.
  late final AnimationController _chrome;
  late final Animation<double> _chromeCurve;

  /// A scroll direction must persist this long before the chrome reacts. A
  /// finger held still keeps firing idle-flicks in both directions, and the
  /// pending action gets cancelled each time — so jitter can't flip the chrome,
  /// only a sustained scroll moves it.
  static const Duration _chromeSettleDelay = Duration(milliseconds: 120);

  Timer? _chromeSettleTimer;

  /// The manager whose played-set signal this pane follows.
  AudioPlayerManager? _playedSource;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _history.addListener(_onTabChanged);
    _chrome = AnimationController(
      vsync: this,
      duration: PlayerTokens.dFast,
      value: 1,
    );
    _chromeCurve = CurvedAnimation(
      parent: _chrome,
      curve: PlayerTokens.cStandard,
    );
    final manager = ref.read(audioPlayerManagerProvider);
    _playedSource = manager;
    manager.queuePlayedRevision.addListener(_reloadPlayed);
  }

  void _reloadPlayed() {
    if (!mounted) return;
    final queueId = _playedSource?.currentQueueId;
    if (queueId == null) return;
    ref.invalidate(queueListensProvider(queueId));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chrome.duration = MotionPolicy.of(context).duration(MotionTokens.fast);
  }

  @override
  void dispose() {
    _playedSource?.queuePlayedRevision.removeListener(_reloadPlayed);
    _cancelChromeSettle();
    _history.removeListener(_onTabChanged);
    if (widget.history == null) _history.dispose();
    _chrome.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    setState(() {});
    _chrome.forward();
  }

  void _cancelChromeSettle() {
    _chromeSettleTimer?.cancel();
    _chromeSettleTimer = null;
  }

  void _scheduleChromeAction(VoidCallback action) {
    _chromeSettleTimer?.cancel();
    _chromeSettleTimer = Timer(_chromeSettleDelay, () {
      _chromeSettleTimer = null;
      action();
    });
  }

  /// Notifications bubble up from whichever list is currently showing, so one
  /// listener here covers both segments. Boost to 120Hz while actively
  /// scrolling on 30/60/90/120 dynamic panels.
  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification.direction != ScrollDirection.idle) {
      DisplayRefreshService.instance.boost120();
    }

    // The one preference governs the app bars and this chrome: with auto-hide
    // off the chrome stays put, so nothing here may touch it.
    if (!ref.read(settingsProvider).autoHideBottomBarOnScroll) {
      _cancelChromeSettle();
      if (_chrome.value < 1) _chrome.forward();
      return false;
    }

    switch (notification.direction) {
      case ScrollDirection.reverse:
        // Nothing to hide for a list that doesn't actually scroll.
        if (notification.metrics.maxScrollExtent > 0) {
          _scheduleChromeAction(() => _chrome.reverse());
        } else {
          _cancelChromeSettle();
        }
      case ScrollDirection.forward:
        _scheduleChromeAction(() => _chrome.forward());
      case ScrollDirection.idle:
        break;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context);

    // If auto-hide is switched off while this pane is alive, whatever is
    // hidden comes straight back — the setting wins over the current state.
    ref.listen(
      settingsProvider.select((s) => s.autoHideBottomBarOnScroll),
      (_, autoHide) {
        if (!autoHide && _chrome.value < 1) {
          _cancelChromeSettle();
          _chrome.forward();
        }
      },
    );

    return Column(
      children: [
        if (widget.history == null)
          _CollapsibleChrome(
            animation: _chromeCurve,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                PlayerTokens.gutter,
                PlayerTokens.s1,
                PlayerTokens.gutter,
                0,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: HeadingTabs(
                  labels: [l10n.queueTabUpNext, l10n.queueTabHistory],
                  selected: _history.value ? 1 : 0,
                  onSelected: (index) => _history.value = index == 1,
                ),
              ),
            ),
          ),
        Expanded(
          child: NotificationListener<UserScrollNotification>(
            onNotification: _onUserScroll,
            child: AnimatedSwitcher(
              duration: PlayerTokens.dFast,
              child: _history.value
                  ? ProgressiveEdgeFade(
                      key: const ValueKey('history'),
                      child: _HistoryList(accent: widget.accent),
                    )
                  : _UpNextList(
                      key: const ValueKey('upnext'),
                      accent: widget.accent,
                      chrome: _chromeCurve,
                      framed: widget.history != null,
                      paneVisible: widget.paneVisible,
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Collapses its child upward — height and opacity together — so the queue
/// chrome gets out of the way while scrolling without leaving a gap behind.
class _CollapsibleChrome extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;

  const _CollapsibleChrome({required this.animation, required this.child});

  @override
  Widget build(BuildContext context) {
    return SizeTransition(
      sizeFactor: animation,
      alignment: Alignment.topCenter,
      child: FadeTransition(opacity: animation, child: child),
    );
  }
}

// ---------------------------------------------------------------------------
// Up Next
// ---------------------------------------------------------------------------

class _UpNextList extends ConsumerStatefulWidget {
  final Color accent;

  /// The pane's collapse animation — the summary row rides it so it hides in
  /// step with the segment pill.
  final Animation<double> chrome;

  /// The page around the list already shows the actions and the playing song.
  final bool framed;
  final ValueListenable<bool>? paneVisible;

  const _UpNextList({
    super.key,
    required this.accent,
    required this.chrome,
    required this.framed,
    this.paneVisible,
  });

  @override
  ConsumerState<_UpNextList> createState() => _UpNextListState();
}

class _UpNextListState extends ConsumerState<_UpNextList>
    with TickerProviderStateMixin {
  /// Rough height of the 'Played' section header, used only to get the current
  /// row built before [_snapCurrentToTop] measures it exactly.
  static const double _sectionHeaderHeight = 40;

  final ScrollController _scrollController = ScrollController();

  /// Marks the current track's row so it can be measured rather than estimated.
  final GlobalKey _currentRowKey = GlobalKey();

  /// Queue ids dismissed locally, so a swiped row disappears immediately
  /// instead of flickering until the manager's notifier catches up.
  final Set<String> _dismissed = <String>{};

  _PendingRemoval? _pendingRemoval;

  /// The undo window, 1 → 0, drawn as the line under the bar.
  late final AnimationController _undoLeft = AnimationController(
    vsync: this,
    duration: PlayerTokens.dQueueUndo,
    value: 1,
  );

  /// The bar's presence, 0 → 1, so it never cuts in or out.
  late final AnimationController _undoIn =
      AnimationController.unbounded(vsync: this);

  bool _didAutoScroll = false;
  bool _undoInFlight = false;

  /// The row that last changed place, and when, so [MotionPop] can announce
  /// the move instead of letting the list teleport.
  String? _poppedId;
  DateTime? _poppedAt;

  void _onPaneVisible() {
    if (!(widget.paneVisible?.value ?? false)) return;
    setState(() => _didAutoScroll = false);
  }

  @override
  void initState() {
    super.initState();
    widget.paneVisible?.addListener(_onPaneVisible);
    _undoLeft.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) _dismissUndo();
    });
  }

  @override
  void dispose() {
    widget.paneVisible?.removeListener(_onPaneVisible);
    _undoLeft.dispose();
    _undoIn.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Offers the undo, replacing any offer still up and restarting its window.
  void _offerUndo(_PendingRemoval pending) {
    setState(() => _pendingRemoval = pending);
    if (MotionPolicy.read(context).reduceMotion) {
      _undoIn.value = 1;
    } else {
      _undoIn.animateWith(
        SpringSimulation(MotionSprings.bannerIn, _undoIn.value, 1, 0),
      );
    }
    _undoLeft
      ..stop()
      ..value = 1
      ..reverse();
  }

  /// Takes the bar away once it has left the screen, so the exit has a subject.
  void _dismissUndo() {
    _undoLeft.stop();
    final pending = _pendingRemoval;
    if (pending == null) return;
    if (MotionPolicy.read(context).reduceMotion) {
      _undoIn.value = 0;
      setState(() => _pendingRemoval = null);
      return;
    }
    _undoIn
        .animateWith(
      SpringSimulation(
        MotionSprings.bannerOut,
        _undoIn.value,
        0,
        _undoIn.velocity,
      ),
    )
        .whenComplete(() {
      if (!mounted || !identical(_pendingRemoval, pending)) return;
      setState(() => _pendingRemoval = null);
      _undoIn.value = 0;
    });
  }

  /// Opens the list on the current track, pinned to the top, so what's coming
  /// up is what you see first — played rows stay one scroll up.
  void _autoScrollToCurrent(int currentIndex) {
    if (_didAutoScroll || currentIndex < 0) return;
    _didAutoScroll = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;

      // Estimate first: rows below the fold are never built, so the current
      // row has no context to measure until something near it is on screen.
      final estimate = currentIndex == 0
          ? 0.0
          : _sectionHeaderHeight + currentIndex * PlayerTokens.rowHeight;
      _scrollController.jumpTo(
        estimate.clamp(0.0, _scrollController.position.maxScrollExtent),
      );

      WidgetsBinding.instance.addPostFrameCallback((_) => _snapCurrentToTop());
    });
  }

  /// Corrects the estimate once the row is real — row heights are uniform but
  /// the section headers and paddings around them are not.
  void _snapCurrentToTop() {
    if (!mounted || !_scrollController.hasClients) return;

    final box = _currentRowKey.currentContext?.findRenderObject() as RenderBox?;
    final viewport = box == null ? null : RenderAbstractViewport.maybeOf(box);
    if (box == null || viewport == null) return;

    final position = _scrollController.position;
    final target = viewport
        .getOffsetToReveal(box, 0)
        .offset
        .clamp(position.minScrollExtent, position.maxScrollExtent);

    if ((target - position.pixels).abs() < 0.5) return;
    _scrollController.jumpTo(target);
  }

  /// [hideFirst] is off when the row already has an exit animation of its own
  /// (a [RemovableEntry] shrink); hiding it as well would cut that short.
  ///
  /// The index is resolved here rather than passed in: an exit animation keeps
  /// the queue unchanged for a few frames, so a captured index can go stale.
  Future<void> _remove(
    AudioPlayerManager audioManager,
    QueueItem item, {
    bool hideFirst = true,
  }) async {
    if (hideFirst) setState(() => _dismissed.add(item.queueId));

    final int index = audioManager.queueNotifier.value
        .indexWhere((queued) => queued.queueId == item.queueId);
    if (index < 0) {
      if (hideFirst) _restoreRow(item.queueId);
      return;
    }

    try {
      await audioManager.removeFromQueue(index);
    } catch (_) {
      // Rare failure path — same Dismissible hazard as _addToTop: the row must
      // actually leave the tree before it can come back.
      if (hideFirst) _restoreRow(item.queueId);
      return;
    }

    if (!mounted) return;
    _offerUndo(_PendingRemoval(item: item, index: index));
  }

  /// The left-to-right swipe: push the entry to the top of the upcoming
  /// section. Nothing leaves the queue, so nothing needs an undo path —
  /// the reorder itself is the reversible action.
  Future<void> _addToTop(
    AudioPlayerManager audioManager,
    QueueItem item,
    List<QueueItem> queue,
  ) async {
    final absolute =
        queue.indexWhere((queued) => queued.queueId == item.queueId);
    if (absolute == -1) return;

    // The Dismissible must leave the tree the moment onDismissed fires — it
    // asserts if it survives its resize animation. Hide the row exactly like
    // _remove does, then bring it back once the move has actually landed.
    setState(() => _dismissed.add(item.queueId));

    try {
      await audioManager.moveUpcomingToTop(item.queueId);
    } catch (_) {
      // The move failed, so the row simply stays where it is.
    }

    if (!mounted) return;
    _popRow(item.queueId);
    _restoreRow(item.queueId);
  }

  /// Popping the row that just moved is what makes the reorder legible: the eye
  /// follows the item that scaled, not the hole it left behind.
  void _popRow(String queueId) {
    if (!mounted) return;
    setState(() {
      _poppedId = queueId;
      _poppedAt = DateTime.now();
    });
  }

  /// Brings a hidden row back after the next frame. The manager's mutation can
  /// resolve within the same microtask turn as [Dismissible.onDismissed], so
  /// restoring in that turn rebuilds the row before its resize animation ever
  /// saw it leave the tree — which trips the "dismissed Dismissible is still
  /// part of the tree" assert. Waiting one frame guarantees the unmount.
  void _restoreRow(String queueId) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_dismissed.contains(queueId)) return;
      setState(() => _dismissed.remove(queueId));
    });
  }

  /// Wide-window equivalent of the left-swipe: no Dismissible surrounds the
  /// row, so no hide-then-restore dance is needed — the move just lands.
  Future<void> _moveToTopNow(
    AudioPlayerManager audioManager,
    QueueItem item,
  ) async {
    try {
      await audioManager.moveUpcomingToTop(item.queueId);
    } catch (_) {
      // The row stays where it is; the next queue update re-renders it.
      return;
    }
    _popRow(item.queueId);
  }

  /// Cursor-anchored context menu for a wide-window queue row. Replaces both
  /// swipe directions: Move to top (was left-swipe), Remove (was right-swipe).
  Future<void> _showWideRowMenu(
    BuildContext context,
    Offset globalPosition,
    AudioPlayerManager audioManager,
    QueueItem item,
  ) async {
    final l10n = AppLocalizations.of(context);
    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlayBox == null) return;
    final exit = MotionPolicy.read(context).duration(MotionTokens.slow);
    final position = RelativeRect.fromRect(
      globalPosition & const Size(1, 1),
      Offset.zero & overlayBox.size,
    );

    final selection = await showMenu<String>(
      context: context,
      position: position,
      items: [
        PopupMenuItem(
          value: 'play',
          child: Row(
            children: [
              Icon(Icons.play_arrow_rounded, size: 20),
              SizedBox(width: PlayerTokens.s2),
              Text(l10n.songListPlay),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'top',
          child: Row(
            children: [
              Icon(Icons.vertical_align_top_rounded, size: 20),
              SizedBox(width: PlayerTokens.s2),
              Text(l10n.queueActionMoveToTop),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'remove',
          child: Row(
            children: [
              Icon(
                Icons.delete_outline_rounded,
                size: 20,
                color: Colors.redAccent,
              ),
              SizedBox(width: PlayerTokens.s2),
              Text(
                l10n.queueActionRemove,
                style: TextStyle(color: Colors.redAccent),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'more',
          child: Row(
            children: [
              Icon(Icons.more_horiz_rounded, size: 20),
              SizedBox(width: PlayerTokens.s2),
              Text(l10n.queueActionSongOptions),
            ],
          ),
        ),
      ],
    );
    if (!mounted || selection == null) return;

    switch (selection) {
      case 'play':
        _jumpTo(audioManager, item);
      case 'top':
        await _moveToTopNow(audioManager, item);
      case 'remove':
        await AnimatedRemoval.run(
          'queue_${item.queueId}',
          () => _remove(audioManager, item, hideFirst: false),
          exit: exit,
        );
      case 'more':
        if (!context.mounted) return;
        showSongOptionsMenu(
          context,
          ref,
          item.song.filename,
          item.song.title,
          song: item.song,
        );
    }
  }

  /// [rowContext] sits under the row's [SongCoverScope], so the menu flies
  /// that row's cover.
  void _showSongOptions(BuildContext rowContext, Song song) {
    MotionHaptics.medium();
    showSongOptionsMenu(rowContext, ref, song.filename, song.title, song: song);
  }

  static Widget _coverScoped(WidgetBuilder builder) =>
      SongCoverScope(child: Builder(builder: builder));

  Future<void> _undo(AudioPlayerManager audioManager) async {
    final pending = _pendingRemoval;
    // The bar stays tappable through its exit; a second tap must not insert
    // the track twice.
    if (pending == null || _undoInFlight) return;
    _undoInFlight = true;

    final length = audioManager.queueNotifier.value.length;
    await audioManager.insertIntoQueue(
      pending.index.clamp(0, length),
      pending.item,
    );

    _undoInFlight = false;
    if (!mounted) return;
    setState(() => _dismissed.remove(pending.item.queueId));
    _popRow(pending.item.queueId);
    _dismissUndo();
  }

  @override
  Widget build(BuildContext context) {
    final audioManager = ref.watch(audioPlayerManagerProvider);
    final l10n = AppLocalizations.of(context);
    final animatedWave =
        ref.watch(settingsProvider.select((s) => s.animatedSoundWaveEnabled));
    final visualizerMode =
        ref.watch(settingsProvider.select((s) => s.visualizerMode));

    return ValueListenableBuilder<List<QueueItem>>(
      valueListenable: audioManager.queueNotifier,
      builder: (context, queue, _) {
        return StreamBuilder<int?>(
          stream: audioManager.settledCurrentIndexStream,
          initialData: audioManager.player.currentIndex,
          builder: (context, snapshot) {
            final currentIndex = snapshot.data ?? -1;
            _autoScrollToCurrent(currentIndex);

            // Played listens come from the play events recorded against this
            // queue's id, so they are what was actually heard. Slicing the
            // queue by the current index also counted entries a restored or
            // reordered queue had merely moved behind the playhead.
            final queueId = audioManager.currentQueueId;
            final listens = queueId == null
                ? const <QueueListen>[]
                : ref.watch(queueListensProvider(queueId)).value ??
                    const <QueueListen>[];
            final current = currentIndex >= 0 && currentIndex < queue.length
                ? queue[currentIndex]
                : null;
            // Now Playing already shows the current listen.
            final currentListen = audioManager.currentListenId;
            final played = [
              for (final listen in listens)
                if (currentListen == null || listen.id != currentListen) listen,
            ];
            final upcoming =
                (currentIndex >= 0 ? queue.skip(currentIndex + 1) : queue)
                    .where((item) => !_dismissed.contains(item.queueId))
                    .toList();

            if (queue.isEmpty) return _buildEmptyState(context);

            return Column(
              children: [
                if (!widget.framed)
                  _CollapsibleChrome(
                    animation: widget.chrome,
                    child: _buildSummary(context, upcoming, audioManager),
                  ),
                Expanded(
                  child: Stack(
                    children: [
                      ProgressiveEdgeFade(
                        child: CustomScrollView(
                          controller: _scrollController,
                          physics: const MotionScrollPhysics(),
                          slivers: [
                            if (played.isNotEmpty) ...[
                              SliverToBoxAdapter(
                                child: PlayerSectionHeader(
                                    label: l10n.queueSectionPlayed),
                              ),
                              // Fixed extent, so opening past a long history
                              // does not lay out every played row first.
                              SliverFixedExtentList.builder(
                                itemExtent: PlayerTokens.rowHeight,
                                itemCount: played.length,
                                itemBuilder: (context, index) {
                                  final listen = played[index];
                                  return _coverScoped(
                                    (rowContext) => PlayerTrackRow(
                                      song: listen.song,
                                      accent: widget.accent,
                                      isPlayed: true,
                                      // One row per listen, so the time is what
                                      // separates a repeated track from a
                                      // duplicate row.
                                      trailing: Text(
                                        _listenTime(context, listen.playedAt),
                                        style: PlayerTokens.meta(context),
                                      ),
                                      onTap: () => _jumpToPlayed(
                                          audioManager, listen.song),
                                      onLongPress: () => _showSongOptions(
                                          rowContext, listen.song),
                                    ),
                                  );
                                },
                              ),
                              if (!widget.framed)
                                SliverToBoxAdapter(
                                  child: PlayerSectionHeader(
                                      label: l10n.queueSectionNowPlaying),
                                ),
                            ],
                            if (current != null && !widget.framed)
                              SliverToBoxAdapter(
                                child: StreamBuilder<PlayerState>(
                                  stream: audioManager.player.playerStateStream,
                                  initialData: audioManager.player.playerState,
                                  builder: (context, stateSnapshot) {
                                    final playing =
                                        stateSnapshot.data?.playing ?? false;
                                    return Padding(
                                      key: _currentRowKey,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: PlayerTokens.s1,
                                      ),
                                      child: _coverScoped(
                                        (rowContext) => PlayerTrackRow(
                                          song: current.song,
                                          accent: widget.accent,
                                          isCurrent: true,
                                          onLongPress: () => _showSongOptions(
                                              rowContext, current.song),
                                          showAnimatedWave: animatedWave &&
                                              playing &&
                                              visualizerMode !=
                                                  VisualizerMode.off,
                                          visualizerMode: visualizerMode,
                                          onIndicatorTap: () {
                                            MotionHaptics.selection();
                                            audioManager.togglePlayPause();
                                          },
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            if (upcoming.isNotEmpty) ...[
                              SliverToBoxAdapter(
                                child: widget.framed && played.isEmpty
                                    ? const SizedBox.shrink()
                                    : PlayerSectionHeader(
                                        label: l10n.queueSectionUpNext,
                                      ),
                              ),
                              // The page's own heading already says what this
                              // is, so opening scrolls past the one above.
                              if (widget.framed)
                                SliverToBoxAdapter(
                                  child: SizedBox(key: _currentRowKey),
                                ),
                              SliverReorderableList(
                                itemCount: upcoming.length,
                                onReorderItem: (oldIndex, newIndex) => _reorder(
                                  audioManager,
                                  queue,
                                  upcoming,
                                  oldIndex,
                                  newIndex,
                                ),
                                itemBuilder: (context, index) {
                                  final item = upcoming[index];
                                  return _buildUpcomingRow(
                                    context,
                                    audioManager,
                                    queue,
                                    item,
                                    index,
                                  );
                                },
                              ),
                            ],
                            const SliverToBoxAdapter(
                              child: SizedBox(
                                height: ProgressiveEdgeFade.defaultHeight,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_pendingRemoval != null)
                        Positioned(
                          left: PlayerTokens.s4,
                          right: PlayerTokens.s4,
                          bottom: PlayerTokens.s4,
                          child: AnimatedBuilder(
                            animation: _undoIn,
                            builder: (context, child) {
                              final double t = _undoIn.value;
                              return Opacity(
                                opacity: t.clamp(0.0, 1.0),
                                // Its own height, so it rises from under the
                                // edge without a magic distance.
                                child: FractionalTranslation(
                                  translation: Offset(0, 1 - t),
                                  child: child,
                                ),
                              );
                            },
                            child: _UndoBar(
                              song: _pendingRemoval!.item.song,
                              accent: widget.accent,
                              left: _undoLeft,
                              onUndo: () => _undo(audioManager),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildUpcomingRow(
    BuildContext context,
    AudioPlayerManager audioManager,
    List<QueueItem> queue,
    QueueItem item,
    int index,
  ) {
    // Wide windows are mouse-first: swipe makes no sense with a mouse, so the
    // row drops Dismissible entirely in favour of a cursor-anchored right-click
    // menu, and the whole row becomes the drag handle. Narrow windows
    // (phones, portrait tablets) keep the touch behaviour below untouched.
    final platform = Theme.of(context).platform;
    final desktop = platform == TargetPlatform.macOS ||
        platform == TargetPlatform.windows ||
        platform == TargetPlatform.linux;
    final String removalId = 'queue_${item.queueId}';
    final Object? popTrigger = _poppedId == item.queueId ? _poppedAt : null;
    if (desktop || WideLayout.isWide(context)) {
      return RemovableEntry(
        key: ValueKey('upnext_${item.queueId}'),
        id: removalId,
        child: MotionPop(
          trigger: popTrigger,
          child: SongCoverScope(
            child: _WideUpcomingRow(
              accent: widget.accent,
              item: item,
              index: index,
              onTap: () => _jumpTo(audioManager, item),
              onMoveToTop: () => _moveToTopNow(audioManager, item),
              onRemove: () {
                AnimatedRemoval.run(
                  removalId,
                  () => _remove(audioManager, item, hideFirst: false),
                  exit: MotionPolicy.read(context).duration(MotionTokens.slow),
                );
              },
              onShowOptions: (rowContext) =>
                  _showSongOptions(rowContext, item.song),
              onOpenMenu: (rowContext, position) => _showWideRowMenu(
                rowContext,
                position,
                audioManager,
                item,
              ),
            ),
          ),
        ),
      );
    }
    return SwipeActionRow(
      key: ValueKey('upnext_${item.queueId}'),
      dismissKey: ValueKey('upnext_dismiss_${item.queueId}'),
      startAction: SwipeAction(
        label: AppLocalizations.of(context).queueSwipeAddToTop,
        icon: Icons.vertical_align_top_rounded,
        color: Theme.of(context).colorScheme.primary,
      ),
      endAction: SwipeAction(
        label: AppLocalizations.of(context).queueActionRemove,
        color: AppTokens.danger,
        icon: Icons.delete_outline_rounded,
      ),
      onDismissed: (direction) {
        if (direction == DismissDirection.startToEnd) {
          _addToTop(audioManager, item, queue);
        } else {
          _remove(audioManager, item);
        }
      },
      padding: EdgeInsets.zero,
      child: MotionPop(
        trigger: popTrigger,
        child: _coverScoped(
          (rowContext) => PlayerTrackRow(
            song: item.song,
            accent: widget.accent,
            onTap: () => _jumpTo(audioManager, item),
            onLongPress: () => _showSongOptions(rowContext, item.song),
            trailing: ReorderableDragStartListener(
              index: index,
              child: Icon(
                Icons.drag_handle_rounded,
                color: Colors.white.withValues(alpha: PlayerTokens.aTertiary),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The visible list is a filtered slice of the real queue, so indices must be
  /// mapped back through queueId before touching the manager — passing the
  /// visible index straight through would reorder the wrong track.
  void _reorder(
    AudioPlayerManager audioManager,
    List<QueueItem> queue,
    List<QueueItem> upcoming,
    int oldIndex,
    int newIndex,
  ) {
    MotionHaptics.selection();

    final moved = upcoming[oldIndex];
    final fromAbsolute =
        queue.indexWhere((queued) => queued.queueId == moved.queueId);
    if (fromAbsolute == -1) return;

    // onReorderItem reports the item's *final* index, while reorderQueue speaks
    // the insertion-slot convention (it subtracts one itself when moving down).
    // Convert back to a slot before translating visible -> absolute.
    final slot = newIndex > oldIndex ? newIndex + 1 : newIndex;

    final int toAbsolute;
    if (slot < upcoming.length) {
      // Land immediately in front of whatever the item was dropped above.
      toAbsolute = queue.indexWhere(
        (queued) => queued.queueId == upcoming[slot].queueId,
      );
    } else {
      final lastAbsolute = queue.indexWhere(
        (queued) => queued.queueId == upcoming.last.queueId,
      );
      toAbsolute = lastAbsolute < 0 ? -1 : lastAbsolute + 1;
    }

    if (toAbsolute < 0) return;
    audioManager.reorderQueue(fromAbsolute, toAbsolute);
  }

  /// Tapping any row plays it next and skips onto it — the manager decides
  /// whether that means moving an upcoming entry up or copying a played one,
  /// so nothing before the current track is ever disturbed.
  void _jumpTo(AudioPlayerManager audioManager, QueueItem item) {
    MotionHaptics.selection();
    unawaited(audioManager.jumpToQueueItem(item.queueId));
  }

  String _listenTime(BuildContext context, DateTime at) {
    return MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
  }

  /// Jumps to the queue entry holding a song that has already played.
  ///
  /// The entry is looked up by filename because a reorder gives the same track
  /// a new queue id; a track that has since left the queue does nothing.
  void _jumpToPlayed(AudioPlayerManager audioManager, Song song) {
    final item = audioManager.queueNotifier.value
        .where((queued) => queued.song.filename == song.filename)
        .firstOrNull;
    if (item == null) return;
    _jumpTo(audioManager, item);
  }

  static int _secondsOf(List<QueueItem> items) => items.fold<int>(
        0,
        (total, item) => total + (item.song.duration?.inSeconds ?? 0),
      );

  Widget _buildSummary(
    BuildContext context,
    List<QueueItem> upcoming,
    AudioPlayerManager audioManager,
  ) {
    final remaining = DurationFormatter.formatRemaining(_secondsOf(upcoming));
    final count = upcoming.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        PlayerTokens.gutter,
        0,
        PlayerTokens.s2,
        0,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: AppLocalizations.of(context).queueSongCount(count),
                    style: PlayerTokens.trackSubtitle(context)
                        .copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (remaining.isNotEmpty)
                    TextSpan(
                      text: AppLocalizations.of(context)
                          .queueRemainingSuffix(remaining),
                      style: PlayerTokens.meta(context),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: AppLocalizations.of(context).queueShuffleUpcomingTooltip,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.shuffle_rounded, size: 20),
            color: Colors.white.withValues(alpha: PlayerTokens.aSecondary),
            onPressed: () {
              MotionHaptics.selection();
              // A one-off reshuffle of what is already queued — this does not
              // touch the shuffle/ordered mode, which lives on the player pane.
              audioManager.shuffleUpcoming();
            },
          ),
          IconButton(
            tooltip: AppLocalizations.of(context).queueSaveAsPlaylist,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.playlist_add_rounded, size: 22),
            color: Colors.white.withValues(alpha: PlayerTokens.aSecondary),
            onPressed: () => saveQueueAsPlaylist(context, ref),
          ),
          IconButton(
            tooltip: AppLocalizations.of(context).queueClearUpcomingTooltip,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.delete_sweep_rounded, size: 20),
            color: Colors.white.withValues(alpha: PlayerTokens.aSecondary),
            onPressed: () => confirmClearUpcoming(context, ref),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.queue_music_rounded,
            size: 44,
            color: Colors.white.withValues(alpha: PlayerTokens.aTertiary),
          ),
          const SizedBox(height: PlayerTokens.s3),
          Text(AppLocalizations.of(context).queueEmpty,
              style: PlayerTokens.paneTitle(context)),
        ],
      ),
    );
  }
}

class _PendingRemoval {
  final QueueItem item;
  final int index;

  const _PendingRemoval({required this.item, required this.index});
}

/// Wide-window queue row: the entire row is the drag handle (left-mouse drag
/// anywhere reorders), right-click opens a cursor-anchored queue menu and a
/// long press opens the song options. No Dismissible — swipe is a touch
/// gesture.
///
/// The reorderable list requires a key on every child; the parent puts the
/// `upnext_<queueId>` key on the [RemovableEntry] that wraps this row.
class _WideUpcomingRow extends StatefulWidget {
  final Color accent;
  final QueueItem item;
  final int index;
  final VoidCallback onTap;
  final VoidCallback onMoveToTop;
  final VoidCallback onRemove;
  final void Function(BuildContext rowContext) onShowOptions;
  final void Function(BuildContext rowContext, Offset globalPosition)
      onOpenMenu;

  const _WideUpcomingRow({
    required this.accent,
    required this.item,
    required this.index,
    required this.onTap,
    required this.onMoveToTop,
    required this.onRemove,
    required this.onShowOptions,
    required this.onOpenMenu,
  });

  @override
  State<_WideUpcomingRow> createState() => _WideUpcomingRowState();
}

class _WideUpcomingRowState extends State<_WideUpcomingRow> {
  bool _hovering = false;

  /// Left-mouse drag anywhere on the row reorders it. Touch pointers are
  /// deliberately ignored here — a touch drag must scroll the list, and touch
  /// reordering goes through the 48px handle below. When a mouse press lands
  /// on the handle both recognizers fire, but the gesture arena lets exactly
  /// one of them win, so no press can start two drags.
  void _startMouseDrag(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    if (event.buttons != kPrimaryMouseButton) return;
    SliverReorderableList.maybeOf(context)?.startItemDragReorder(
      index: widget.index,
      event: event,
      recognizer: ImmediateMultiDragGestureRecognizer(debugOwner: this)
        ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PlayerTokens.s3),
      child: Listener(
        onPointerDown: _startMouseDrag,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovering = true),
          onExit: (_) => setState(() => _hovering = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onSecondaryTapDown: (details) =>
                widget.onOpenMenu(context, details.globalPosition),
            onLongPress: () => widget.onShowOptions(context),
            child: AnimatedContainer(
              duration: PlayerTokens.dFast,
              curve: PlayerTokens.cStandard,
              decoration: BoxDecoration(
                color: _hovering
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.transparent,
                borderRadius: PlayerTokens.brMd,
              ),
              child: PlayerTrackRow(
                song: widget.item.song,
                accent: widget.accent,
                onTap: widget.onTap,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_hovering) ...[
                      IconButton(
                        tooltip:
                            AppLocalizations.of(context).queueActionMoveToTop,
                        icon: const Icon(
                          Icons.vertical_align_top_rounded,
                          size: 20,
                        ),
                        color: Colors.white54,
                        onPressed: widget.onMoveToTop,
                      ),
                      IconButton(
                        tooltip: AppLocalizations.of(context)
                            .queueRemoveFromQueueTooltip,
                        icon: const Icon(Icons.close_rounded, size: 20),
                        color: Colors.white54,
                        onPressed: widget.onRemove,
                      ),
                    ],
                    // Touch drag path: a full 48px target, up from the bare
                    // ~24px icon the narrow row uses. Confined to the handle
                    // so touch scrolls starting anywhere else still scroll.
                    ReorderableDragStartListener(
                      index: widget.index,
                      child: const MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Icon(
                            Icons.drag_handle_rounded,
                            size: 22,
                            color: Colors.white54,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The offer that follows a removal: what left the queue, how long there is to
/// take it back, and the countdown draining under it.
class _UndoBar extends StatelessWidget {
  final Song song;
  final Color accent;

  /// 1 → 0 across the undo window.
  final Animation<double> left;

  final VoidCallback onUndo;

  const _UndoBar({
    required this.song,
    required this.accent,
    required this.left,
    required this.onUndo,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    // The one remaining glass surface: it floats over the scrolling list, so it
    // needs its own backing to stay readable.
    return PlayerGlassSurface(
      strong: true,
      padding: const EdgeInsets.all(PlayerTokens.s2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              AlbumArtImage(
                url: song.coverUrl ?? '',
                width: PlayerTokens.dockArtSize,
                height: PlayerTokens.dockArtSize,
                borderRadius: PlayerTokens.rSm,
              ),
              const SizedBox(width: PlayerTokens.s3),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PlayerTokens.trackTitle(context),
                    ),
                    Text(
                      l10n.queueRemovedLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PlayerTokens.meta(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: PlayerTokens.s2),
              FilledButton(
                onPressed: onUndo,
                style: FilledButton.styleFrom(
                  backgroundColor: accent.withValues(alpha: 0.18),
                  foregroundColor: accent,
                  textStyle: PlayerTokens.meta(context)
                      .copyWith(fontWeight: FontWeight.w700),
                  minimumSize: const Size(0, 36),
                  padding:
                      const EdgeInsets.symmetric(horizontal: PlayerTokens.s3),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: PlayerTokens.brPill,
                  ),
                ),
                child: Text(l10n.queueUndo),
              ),
            ],
          ),
          const SizedBox(height: PlayerTokens.s2),
          AnimatedBuilder(
            animation: left,
            builder: (context, _) => ClipRRect(
              borderRadius: PlayerTokens.brPill,
              child: LinearProgressIndicator(
                value: left.value.clamp(0.0, 1.0),
                minHeight: 2,
                backgroundColor: Colors.white.withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation<Color>(accent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// History
// ---------------------------------------------------------------------------

class _HistoryList extends ConsumerStatefulWidget {
  final Color accent;

  const _HistoryList({required this.accent});

  @override
  ConsumerState<_HistoryList> createState() => _HistoryListState();
}

class _HistoryListState extends ConsumerState<_HistoryList> {
  String? _expandedId;

  Future<void> _confirmClearAll() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showAppConfirm(
      context,
      title: l10n.historyClearDialogTitle,
      message: l10n.historyClearDialogMessage,
      confirmLabel: l10n.queueClearAll,
      isDanger: true,
    );
    if (confirmed != true || !mounted) return;
    unawaited(Future.sync(ref.read(queueHistoryProvider.notifier).clearAll));
  }

  Future<void> _restore(QueueSnapshot snapshot) async {
    final songs = await ref.read(
      queueSnapshotSongsProvider(snapshot.id).future,
    );
    if (songs.isEmpty || !mounted) return;

    await ref.read(audioPlayerManagerProvider).replaceQueue(
          songs,
          playlistId: snapshot.source == 'shuffle' ? null : snapshot.source,
          forceLinear: true,
          clearCurrentSong: true,
          origin: PlayOrigin.history,
        );
    if (!mounted) return;
    appSnack(
      context,
      AppLocalizations.of(context).historyRestoredCount(songs.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(queueHistoryProvider);
    final l10n = AppLocalizations.of(context);

    return history.when(
      loading: () => const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 2.4),
        ),
      ),
      error: (error, _) => Center(
        child: Text(AppLocalizations.of(context).historyLoadError,
            style: PlayerTokens.meta(context)),
      ),
      data: (snapshots) {
        if (snapshots.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.history_rounded,
                  size: 44,
                  color: Colors.white.withValues(alpha: PlayerTokens.aTertiary),
                ),
                const SizedBox(height: PlayerTokens.s3),
                Text(AppLocalizations.of(context).historyEmptyTitle,
                    style: PlayerTokens.paneTitle(context)),
                const SizedBox(height: PlayerTokens.s1),
                Text(
                  AppLocalizations.of(context).historyEmptyMessage,
                  style: PlayerTokens.meta(context),
                ),
              ],
            ),
          );
        }

        // Snapshots come back newest-first, so walking them in order and
        // emitting a header whenever the day bucket changes is enough to group
        // them — no sorting or second pass needed.
        final rows = <Object>[
          _HistoryHeader(
            label: AppLocalizations.of(context)
                .historySavedCount(snapshots.length),
            onClearAll: _confirmClearAll,
          ),
        ];
        String? bucket;
        for (final snapshot in snapshots) {
          final label = _dayBucket(l10n, snapshot.createdDateTime);
          if (label != bucket) {
            bucket = label;
            rows.add(label);
          }
          rows.add(snapshot);
        }

        return ListView.builder(
          physics: const MotionScrollPhysics(),
          padding: const EdgeInsets.only(
            bottom: ProgressiveEdgeFade.defaultHeight,
          ),
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];

            if (row is _HistoryHeader) {
              return PlayerSectionHeader(
                label: row.label,
                trailingLabel:
                    AppLocalizations.of(context).historyClearAllTrailing,
                trailingIcon: Icons.delete_sweep_rounded,
                onTrailingTap: row.onClearAll,
              );
            }
            if (row is String) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(
                  PlayerTokens.s5,
                  PlayerTokens.s3,
                  PlayerTokens.s5,
                  PlayerTokens.s1,
                ),
                child: Text(row, style: PlayerTokens.sectionLabel(context)),
              );
            }

            final snapshot = row as QueueSnapshot;
            return _SnapshotCard(
              snapshot: snapshot,
              accent: widget.accent,
              expanded: _expandedId == snapshot.id,
              onToggle: () => setState(
                () => _expandedId =
                    _expandedId == snapshot.id ? null : snapshot.id,
              ),
              onRestore: () => _restore(snapshot),
              onDelete: () => ref
                  .read(queueHistoryProvider.notifier)
                  .deleteSnapshot(snapshot.id),
            );
          },
        );
      },
    );
  }

  static String _dayBucket(AppLocalizations l10n, DateTime when) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(when.year, when.month, when.day);
    final diff = today.difference(day).inDays;

    if (diff <= 0) return l10n.historyDayToday;
    if (diff == 1) return l10n.historyDayYesterday;
    if (diff < 7) return l10n.historyDayThisWeek;
    if (diff < 30) return l10n.historyDayThisMonth;
    return l10n.historyDayEarlier;
  }
}

class _HistoryHeader {
  final String label;
  final VoidCallback onClearAll;

  const _HistoryHeader({required this.label, required this.onClearAll});
}

/// One saved queue. The mosaic on the left is what makes a snapshot
/// identifiable — the stored name is a timestamp, which reads as noise in a
/// list, so covers, source and length do the recognising instead.
class _SnapshotCard extends ConsumerWidget {
  final QueueSnapshot snapshot;
  final Color accent;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  const _SnapshotCard({
    required this.snapshot,
    required this.accent,
    required this.expanded,
    required this.onToggle,
    required this.onRestore,
    required this.onDelete,
  });

  /// How many rows an expanded snapshot lists before it stops. A shuffle of the
  /// whole library can be hundreds of tracks, and this card lives inside
  /// another list, so it must not build all of them.
  static const int _maxExpandedRows = 25;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Resolved straight from the loaded library rather than the database: the
    // snapshot already carries its filenames, so a history list of twenty cards
    // costs one shared map instead of twenty queries.
    final byFilename = ref.watch(songsByFilenameProvider);
    final tracks = snapshot.songFilenames
        .map((filename) => byFilename[filename])
        .whereType<Song>()
        .toList();

    final playlistName = ref.watch(
      userDataProvider.select((state) {
        for (final playlist in state.playlists) {
          if (playlist.id == snapshot.source) return playlist.name;
        }
        return null;
      }),
    );

    final missing = snapshot.songFilenames.length - tracks.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        PlayerTokens.s3,
        PlayerTokens.s1,
        PlayerTokens.s3,
        PlayerTokens.s1,
      ),
      // Flat row on the backdrop rather than a card — a list of stacked
      // bordered boxes is exactly the look being avoided here. Expanding tints
      // the whole block instead of outlining it.
      child: AnimatedContainer(
        duration: PlayerTokens.dFast,
        curve: PlayerTokens.cStandard,
        decoration: BoxDecoration(
          color: expanded
              ? accent.withValues(alpha: 0.10)
              : Colors.white.withValues(alpha: 0.03),
          borderRadius: PlayerTokens.brMd,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            _buildHeader(context, tracks, playlistName),
            AnimatedSize(
              duration: PlayerTokens.dBase,
              curve: PlayerTokens.cStandard,
              alignment: Alignment.topCenter,
              child: expanded
                  ? _buildTracks(context, tracks, missing)
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    List<Song> tracks,
    String? playlistName,
  ) {
    final fromShuffle = snapshot.source == 'shuffle';
    final total = DurationFormatter.formatTotalCompact(tracks);
    final count = snapshot.songFilenames.length;
    final meta = [
      AppLocalizations.of(context).libraryTrackCount(count),
      if (total.isNotEmpty) total,
    ].join(AppLocalizations.of(context).queueMetaSeparator);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.all(PlayerTokens.s3),
          child: Row(
            children: [
              QueueCoverMosaic(
                songs: tracks,
                accent: accent,
                seed: snapshot.id,
              ),
              const SizedBox(width: PlayerTokens.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _title(context, playlistName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PlayerTokens.trackTitle(context)
                          .copyWith(fontSize: 15),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(
                          fromShuffle
                              ? Icons.shuffle_rounded
                              : Icons.queue_music_rounded,
                          size: 12,
                          color: Colors.white
                              .withValues(alpha: PlayerTokens.aTertiary),
                        ),
                        const SizedBox(width: PlayerTokens.s1),
                        Flexible(
                          child: Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlayerTokens.trackSubtitle(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      snapshot.displayDate,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PlayerTokens.meta(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: PlayerTokens.s2),
              _PlayChip(accent: accent, onTap: onRestore),
              AnimatedRotation(
                turns: expanded ? 0.5 : 0,
                duration: PlayerTokens.dFast,
                curve: PlayerTokens.cStandard,
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: Colors.white.withValues(alpha: PlayerTokens.aTertiary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Stored names are timestamps unless the user renamed the snapshot, so a
  /// custom name wins, then the playlist it came from, then the source.
  String _title(BuildContext context, String? playlistName) {
    final isDefaultName = QueueSnapshot.isDefaultName(snapshot.name);
    if (!isDefaultName && snapshot.name.trim().isNotEmpty) return snapshot.name;
    if (playlistName != null && playlistName.trim().isNotEmpty) {
      return playlistName;
    }
    final l10n = AppLocalizations.of(context);
    return snapshot.source == 'shuffle'
        ? l10n.snapshotShuffledQueue
        : l10n.snapshotSavedQueue;
  }

  Widget _buildTracks(BuildContext context, List<Song> tracks, int missing) {
    if (tracks.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          PlayerTokens.s4,
          0,
          PlayerTokens.s4,
          PlayerTokens.s4,
        ),
        child: Text(
          AppLocalizations.of(context).snapshotEmptyTracks,
          style: PlayerTokens.meta(context),
        ),
      );
    }

    final shown = tracks.take(_maxExpandedRows).toList();
    final hidden = tracks.length - shown.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(
          height: 1,
          color: Colors.white.withValues(alpha: 0.08),
        ),
        for (var i = 0; i < shown.length; i++)
          PlayerTrackRow(
            song: shown[i],
            accent: accent,
            index: i,
            onTap: onRestore,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            PlayerTokens.s4,
            PlayerTokens.s1,
            PlayerTokens.s2,
            PlayerTokens.s2,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  [
                    if (hidden > 0)
                      AppLocalizations.of(context).snapshotMoreHidden(hidden),
                    if (missing > 0)
                      AppLocalizations.of(context)
                          .snapshotMissingCount(missing),
                  ].join(AppLocalizations.of(context).queueMetaSeparator),
                  style: PlayerTokens.meta(context),
                ),
              ),
              TextButton.icon(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: Text(AppLocalizations.of(context).actionDelete),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.redAccent.withValues(alpha: 0.9),
                  textStyle: PlayerTokens.meta(context)
                      .copyWith(fontWeight: FontWeight.w700),
                  padding: const EdgeInsets.symmetric(
                    horizontal: PlayerTokens.s3,
                    vertical: PlayerTokens.s1,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Filled accent circle that restores a snapshot. Reads as the one primary
/// action on the card, so the row doesn't need a second icon button competing
/// with it.
class _PlayChip extends StatelessWidget {
  final Color accent;
  final VoidCallback onTap;

  const _PlayChip({required this.accent, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: accent.withValues(alpha: 0.18),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          MotionHaptics.selection();
          onTap();
        },
        child: SizedBox(
          width: 38,
          height: 38,
          child: Icon(Icons.play_arrow_rounded, size: 22, color: accent),
        ),
      ),
    );
  }
}
