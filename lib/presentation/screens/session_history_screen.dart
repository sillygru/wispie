import 'package:flutter/material.dart';
import '../components/app_feedback.dart';
import '../routes/app_page_route.dart';
import '../../l10n/l10n.dart';
import '../components/ambient_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/play_session.dart';
import '../../providers/session_history_provider.dart';
import 'session_detail_screen.dart';
import '../components/app_pull_to_refresh.dart';
import '../tokens/app_tokens.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';
import '../components/app_list_row.dart';
import '../components/app_section_header.dart';
import '../components/app_screen_header.dart';

class SessionHistoryScreen extends ConsumerWidget {
  const SessionHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionsAsync = ref.watch(sessionHistoryProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return AmbientScaffold(
      appBar: AppTopBar(
        title: context.l10n.sessionHistoryTitle,
        actions: [
          IconButton(
            onPressed: () => ref.invalidate(sessionHistoryProvider),
            tooltip: context.l10n.actionRefresh,
            icon: const AppIcon(AppIcons.refresh),
          ),
        ],
      ),
      body: sessionsAsync.when(
        skipLoadingOnReload: true,
        data: (sessions) {
          if (sessions.isEmpty) {
            return _buildEmptyState(context);
          }
          return _buildSessionList(context, sessions,
              onRefresh: () => ref.refresh(sessionHistoryProvider.future));
        },
        loading: () => const AppLoading(),
        error: (error, _) => Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(AppIcons.error, size: 48, color: colorScheme.error),
              const SizedBox(height: 16),
              Text(
                context.l10n.sessionLoadFailed,
                style: TextStyle(color: colorScheme.error),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => ref.refresh(sessionHistoryProvider),
                child: Text(context.l10n.actionRetry),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) => AppEmptyState(
        icon: AppIcons.clock,
        title: context.l10n.sessionEmptyTitle,
        message: context.l10n.sessionEmptyMessage,
      );

  Widget _buildSessionList(BuildContext context, List<PlaySession> sessions,
      {required RefreshCallback onRefresh}) {
    final grouped = sessions.groupByDate();

    return AppPullToRefresh(
      onRefresh: onRefresh,
      builder: (physics) => ListView.builder(
        physics: physics,
        padding: const EdgeInsets.symmetric(vertical: 12),
        itemCount: grouped.length,
        itemBuilder: (context, groupIndex) {
          final group = grouped[groupIndex];
          return _buildDateGroup(context, group);
        },
      ),
    );
  }

  Widget _buildDateGroup(BuildContext context, SessionGroup group) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(label: group.label, large: true),
        for (final session in group.sessions)
          _buildSessionRow(context, session),
      ],
    );
  }

  Widget _buildSessionRow(BuildContext context, PlaySession session) {
    final startTime = session.startDateTime;
    final timeStr =
        '${startTime.hour.toString().padLeft(2, '0')}:${startTime.minute.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppListRow.bandMargin),
      child: AppListRow(
        banded: true,
        leading: const AppRowIcon(icon: AppIcons.clock),
        title: context.l10n.sessionStartedAt(timeStr),
        subtitle: '${context.l10n.queueSongCount(session.songCount)}, '
            '${session.formattedDuration}',
        onTap: () => Navigator.push(
          context,
          AppPageRoute(builder: (_) => SessionDetailScreen(session: session)),
        ),
        trailing: const Padding(
          padding: EdgeInsets.only(right: AppTokens.s2),
          child: AppIcon(
            AppIcons.chevronRight,
            size: AppTokens.iconSm,
            color: AppTokens.fgTertiary,
          ),
        ),
      ),
    );
  }
}
