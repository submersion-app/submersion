import 'package:flutter/material.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/presentation/widgets/dive_spending_section.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/presentation/open_chart_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/expandable_ranking_list.dart';
import 'package:submersion/features/insights/presentation/widgets/my_role_card.dart';
import 'package:submersion/features/insights/presentation/widgets/others_roles_card.dart';
import 'package:submersion/features/insights/presentation/widgets/insights_filtered_scaffold.dart';
import 'package:submersion/features/insights/presentation/widgets/stat_charts.dart';
import 'package:submersion/features/insights/presentation/widgets/stat_section_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';

class InsightsSocialPage extends ConsumerWidget {
  final bool embedded;

  const InsightsSocialPage({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final content = SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSoloVsBuddySection(context, ref),
          const SizedBox(height: 16),
          const MyRoleCard(),
          const SizedBox(height: 16),
          // The roles of the people the diver dived with (issue #5581).
          const OthersRolesCard(),
          const SizedBox(height: Spacing.s16),
          _buildTopBuddiesSection(context, ref),
          const SizedBox(height: 16),
          _buildTopDiveCentersSection(context, ref),
          const SizedBox(height: Spacing.s16),
          // What diving has cost (issue #5286).
          const DiveSpendingSection(),
        ],
      ),
    );

    if (embedded) {
      return content;
    }

    return InsightsFilteredScaffold(
      title: context.l10n.insights_social_appBar_title,
      body: content,
    );
  }

  Widget _buildSoloVsBuddySection(BuildContext context, WidgetRef ref) {
    final soloVsBuddyAsync = ref.watch(soloVsBuddyCountProvider);

    return StatSectionCard(
      title: context.l10n.insights_social_soloVsBuddy_title,
      subtitle: context.l10n.insights_social_soloVsBuddy_subtitle,
      child: soloVsBuddyAsync.when(
        data: (data) {
          final total = data.solo + data.buddy + data.notRecorded;
          if (total == 0) {
            return StatEmptyState(
              icon: Icons.people,
              message: context.l10n.insights_social_soloVsBuddy_empty,
            );
          }

          // A dive with no buddy is only solo when the diver said so; the
          // rest get their own slice (issue #1998), shown only when present.
          return DistributionPieChart(
            data: [
              DistributionSegment(
                label: context.l10n.insights_social_soloVsBuddy_withBuddy,
                count: data.buddy,
                percentage: data.buddy / total * 100,
              ),
              DistributionSegment(
                label: context.l10n.insights_social_soloVsBuddy_solo,
                count: data.solo,
                percentage: data.solo / total * 100,
              ),
              if (data.notRecorded > 0)
                DistributionSegment(
                  label: context.l10n.insights_chart_notRecorded,
                  count: data.notRecorded,
                  percentage: data.notRecorded / total * 100,
                ),
            ],
            colors: [Colors.green, Colors.orange, Colors.grey.shade500],
            onOpenSegment: (index) => openChartDives(
              context,
              ref,
              chart: context.l10n.insights_social_soloVsBuddy_title,
              row: [
                context.l10n.insights_social_soloVsBuddy_withBuddy,
                context.l10n.insights_social_soloVsBuddy_solo,
                context.l10n.insights_chart_notRecorded,
              ][index],
              load: (repository, diverId, scope) async {
                final ids = await repository.getSoloVsBuddyDiveIds(
                  diverId: diverId,
                  filter: scope,
                );
                return [ids.buddy, ids.solo, ids.notRecorded][index];
              },
            ),
          );
        },
        loading: () => const SizedBox(
          height: 200,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (_, _) => StatEmptyState(
          icon: Icons.error_outline,
          message: context.l10n.insights_social_soloVsBuddy_error,
        ),
      ),
    );
  }

  Widget _buildTopBuddiesSection(BuildContext context, WidgetRef ref) {
    final topBuddiesAsync = ref.watch(topBuddiesProvider);

    return StatSectionCard(
      title: context.l10n.insights_social_topBuddies_title,
      subtitle: context.l10n.insights_social_topBuddies_subtitle,
      child: topBuddiesAsync.when(
        data: (data) => ExpandableRankingList(
          items: data,
          countLabel: context.l10n.insights_ranking_countLabel_dives,
          onItemTap: (item) => context.push('/buddies/${item.id}'),
        ),
        loading: () => const SizedBox(
          height: 200,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (_, _) => StatEmptyState(
          icon: Icons.error_outline,
          message: context.l10n.insights_social_topBuddies_error,
        ),
      ),
    );
  }

  Widget _buildTopDiveCentersSection(BuildContext context, WidgetRef ref) {
    final topCentersAsync = ref.watch(topDiveCentersProvider);

    return StatSectionCard(
      title: context.l10n.insights_social_topDiveCenters_title,
      subtitle: context.l10n.insights_social_topDiveCenters_subtitle,
      child: topCentersAsync.when(
        data: (data) => ExpandableRankingList(
          items: data,
          countLabel: context.l10n.insights_ranking_countLabel_dives,
          onItemTap: (item) => context.push('/dive-centers/${item.id}'),
        ),
        loading: () => const SizedBox(
          height: 200,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (_, _) => StatEmptyState(
          icon: Icons.error_outline,
          message: context.l10n.insights_social_topDiveCenters_error,
        ),
      ),
    );
  }
}
