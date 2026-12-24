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
import '../components/app_surface.dart';
import '../tokens/app_tokens.dart';
import '../components/app_icon.dart';
import '../tokens/app_icons.dart';

class SessionHistoryScreen extends ConsumerWidget {
  const SessionHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionsAsync = ref.watch(sessionHistoryProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return AmbientScaffold(
      appBar: AppBar(
        title: Text(context.l10n.sessionHistoryTitle),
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
            return _buildEmptyState(context, colorScheme);
          }
          return _buildSessionList(context, sessions, colorScheme,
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

  Widget _buildEmptyState(BuildContext context, ColorScheme colorScheme) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.5),
              shape: BoxShape.circle,
            ),
            child: AppIcon(
              AppIcons.clock,
              size: 64,
              color: colorScheme.primary.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            context.l10n.sessionEmptyTitle,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.sessionEmptyMessage,
            style: TextStyle(
              fontSize: 16,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionList(
      BuildContext context, List<PlaySession> sessions, ColorScheme colorScheme,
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
          return _buildDateGroup(context, group, colorScheme);
        },
      ),
    );
  }

  Widget _buildDateGroup(
      BuildContext context, SessionGroup group, ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Date Header
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 24,
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  borderRadius: AppTokens.brPill,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                group.label,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: AppTokens.brSm,
                ),
                child: Text(
                  '${group.sessions.length}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
        // Session Cards
        ...group.sessions
            .map((session) => _buildSessionCard(context, session, colorScheme)),
      ],
    );
  }

  Widget _buildSessionCard(
      BuildContext context, PlaySession session, ColorScheme colorScheme) {
    final startTime = session.startDateTime;
    final timeStr =
        '${startTime.hour.toString().padLeft(2, '0')}:${startTime.minute.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: AppSurface(
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: () {
            Navigator.push(
              context,
              AppPageRoute(
                builder: (_) => SessionDetailScreen(session: session),
              ),
            );
          },
          borderRadius: AppTokens.brMd,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // Time indicator
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: AppTokens.brSm,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        timeStr,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 2),
                      AppIcon(
                        AppIcons.clock,
                        size: 14,
                        color: colorScheme.onPrimaryContainer
                            .withValues(alpha: 0.7),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                // Session info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.queueSongCount(session.songCount),
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          AppIcon(
                            AppIcons.timer,
                            size: 14,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            session.formattedDuration,
                            style: TextStyle(
                              fontSize: 13,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // Arrow
                AppIcon(
                  AppIcons.chevronRight,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
