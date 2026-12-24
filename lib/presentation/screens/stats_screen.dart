import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/insights_provider.dart';
import '../components/ambient_scaffold.dart';
import '../components/app_feedback.dart';
import '../components/app_pull_to_refresh.dart';
import '../components/app_screen_header.dart';
import '../../domain/models/listening_insights.dart';
import '../../l10n/l10n.dart';
import '../tokens/app_icons.dart';
import '../tokens/app_tokens.dart';
import '../utils/wide_layout.dart';
import '../widgets/stats/overview_section.dart';
import '../widgets/stats/rhythm_section.dart';
import '../widgets/stats/stats_range_bar.dart';
import '../widgets/stats/taste_profile_section.dart';
import '../widgets/stats/taste_section.dart';
import '../widgets/stats/top_lists_section.dart';

/// Everything the app knows about how you listen.
///
/// Reachable from Profile and the drawer. It is a pushed screen rather than a
/// tab because it is a place you visit deliberately, not one you pass through
/// on the way somewhere else — and because the profile tab has its own job.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = AppTokens.accentOf(context, ref);
    final insights = ref.watch(listeningInsightsProvider);
    // Refreshing keeps the previous value; only a first load should swap the
    // list out, otherwise the scroll position is lost on every refresh.
    final data = insights.value;

    return AmbientScaffold(
      appBar: AppTopBar(title: context.l10n.statsTitle),
      body: AppPullToRefresh(
        // The play log is appended by the player, so a refresh is the only way
        // to pick up a session that ended after the screen was built.
        onRefresh: () {
          ref.invalidate(tasteProfileProvider);
          return ref.refresh(listeningInsightsProvider.future);
        },
        builder: (physics) => CustomScrollView(
          physics: physics,
          slivers: [
            // SliverFillRemaining keeps the view scrollable — and so
            // refreshable — while a single message fills it, which is what
            // makes pull-to-refresh work before the data arrives.
            switch (insights) {
              AsyncError(:final error) when data == null => SliverFillRemaining(
                  hasScrollBody: false,
                  child: AppEmptyState(
                    icon: AppIcons.error,
                    title: context.l10n.statsLoadErrorTitle,
                    message: '$error',
                    tone: AppTone.danger,
                    actionLabel: context.l10n.homeTryAgain,
                    onAction: () => ref.invalidate(listeningInsightsProvider),
                  ),
                ),
              _ when data == null => SliverFillRemaining(
                  hasScrollBody: false,
                  child: AppLoading(
                    message: context.l10n.statsReadingHistory,
                  ),
                ),
              _ when data.isEmpty => SliverFillRemaining(
                  hasScrollBody: false,
                  child: AppEmptyState(
                    icon: AppIcons.analytics,
                    title: context.l10n.statsEmptyTitle,
                    message: context.l10n.statsEmptyMessage,
                  ),
                ),
              _ => SliverToBoxAdapter(
                  child: _StatsBody(insights: data, accent: accent),
                ),
            },
            const SliverPadding(
              padding: EdgeInsets.only(bottom: AppTokens.scrollBottomInset),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatsBody extends StatelessWidget {
  final ListeningInsights insights;
  final Color accent;

  const _StatsBody({required this.insights, required this.accent});

  @override
  Widget build(BuildContext context) {
    final overview = OverviewSection(insights: insights, accent: accent);
    final top = TopListsSection(insights: insights, accent: accent);
    final rhythm = RhythmSection(insights: insights, accent: accent);
    final taste = TasteSection(insights: insights, accent: accent);
    final profile = _TasteProfile(accent: accent);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const StatsRangeBar(),
        Padding(
          padding:
              EdgeInsets.symmetric(horizontal: WideLayoutGutter.of(context)),
          child: WideLayout.isWide(context)
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: _Blocks([overview, rhythm, taste]),
                    ),
                    const SizedBox(width: AppTokens.s6 * 2),
                    Expanded(flex: 2, child: _Blocks([top, profile])),
                  ],
                )
              : _Blocks([overview, top, rhythm, taste, profile]),
        ),
      ],
    );
  }
}

class _Blocks extends StatelessWidget {
  final List<Widget> children;

  const _Blocks(this.children);

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
}

/// Watches the taste model on its own, so the rest of the screen does not wait
/// for it.
class _TasteProfile extends ConsumerWidget {
  final Color accent;

  const _TasteProfile({required this.accent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(tasteProfileProvider);
    if (profile.isLoading && !profile.hasValue) {
      return const AppLoading();
    }
    return TasteProfileSection(profile: profile.value, accent: accent);
  }
}
