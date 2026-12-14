import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_calculator.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route_times.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_sketch.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_buddy_editor.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_passage_fields.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_result_card.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_route_sketch.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The overhead card of the plan editor (issue #5534): the team, the passage
/// from the entrance and the team pace, the result and the route sketch.
class OverheadSection extends ConsumerWidget {
  const OverheadSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overhead = ref.watch(
      divePlanNotifierProvider.select((s) => s.overhead),
    );
    if (overhead == null || !overhead.enabled) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = OverheadUnits(ref.watch(unitFormatterProvider));
    final notifier = ref.read(divePlanNotifierProvider.notifier);
    final result = ref.watch(planOutcomeProvider).overhead;
    final active = result?.divers
        .where((d) => d.diver.isActive)
        .firstOrNull
        ?.diver;

    Future<void> editBuddy(OverheadBuddy buddy, {bool isNew = false}) async {
      final edited = await showOverheadBuddyEditor(
        context,
        buddy: buddy,
        units: units,
      );
      if (edited == null) return;
      notifier.editOverhead(
        (o) => o.copyWith(
          team: isNew
              ? [...o.team, edited]
              : [for (final b in o.team) b.id == edited.id ? edited : b],
        ),
      );
    }

    Widget title(String text) => Padding(
      padding: const EdgeInsets.only(top: Spacing.s12, bottom: Spacing.s4),
      child: Text(text, style: theme.textTheme.titleSmall),
    );

    return Card(
      key: const Key('overheadSection'),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.landscape_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: Spacing.s8),
                Expanded(
                  child: Text(
                    l10n.plannerOverhead_section_title,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            title(l10n.plannerOverhead_team_title),
            ListTile(
              key: const Key('overheadActiveDiver'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person),
              title: Text(l10n.plannerOverhead_team_you),
              subtitle: Text(
                active == null
                    ? l10n.plannerOverhead_result_noGas
                    : l10n.plannerOverhead_team_youSummary(
                        units.sac(active.sacLitersPerMinute),
                        units.volume(active.startLiters),
                      ),
              ),
            ),
            for (final (i, buddy) in overhead.team.indexed)
              ListTile(
                key: ValueKey('overheadBuddy-${buddy.id}'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline),
                title: Text(
                  buddy.name.trim().isEmpty
                      ? l10n.plannerOverhead_team_defaultName(i + 1)
                      : buddy.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  l10n.plannerOverhead_team_buddySummary(
                    units.sac(buddy.sacLitersPerMinute),
                    units.cylinder(buddy.cylinderLiters, buddy.startBar),
                    units.pressure(buddy.startBar),
                    units.pressure(buddy.reserveBar),
                  ),
                ),
                onTap: () => editBuddy(buddy),
                trailing: IconButton(
                  icon: const Icon(Icons.delete, size: 18),
                  tooltip: l10n.plannerOverhead_team_remove,
                  onPressed: () => notifier.editOverhead(
                    (o) => o.copyWith(
                      team: [
                        for (final b in o.team)
                          if (b.id != buddy.id) b,
                      ],
                    ),
                  ),
                ),
              ),
            if (overhead.team.isEmpty)
              Text(
                l10n.plannerOverhead_team_solo,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('overheadAddBuddy'),
                icon: const Icon(Icons.person_add_alt),
                label: Text(l10n.plannerOverhead_team_add),
                onPressed: () => editBuddy(
                  _newBuddy(active, ref.read(divePlanNotifierProvider).sacRate),
                  isNew: true,
                ),
              ),
            ),
            title(l10n.plannerOverhead_entrance),
            OverheadPassageFields(
              info: overhead.entrancePassage,
              units: units,
              onEdit: (edit) => notifier.editOverhead(
                (o) => o.copyWith(entrancePassage: edit(o.entrancePassage)),
              ),
            ),
            PlanNumberField(
              label: l10n.plannerOverhead_pace,
              value: overhead.teamPaceMetersPerMinute == null
                  ? null
                  : units.speedDisplay(overhead.teamPaceMetersPerMinute!),
              hintValue: units.speedDisplay(
                PlanOverhead.defaultTeamPaceMetersPerMinute,
              ),
              suffixText: units.speedSymbol,
              decimals: 0,
              min: 1,
              onChanged: (v) => notifier.editOverhead(
                (o) => v == null || v <= 0
                    ? o.copyWith(clearTeamPace: true)
                    : o.copyWith(
                        teamPaceMetersPerMinute: units.speedMetersPerMin(v),
                      ),
              ),
            ),
            Text(
              l10n.plannerOverhead_paceHelp,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (result != null) ...[
              const Divider(height: Spacing.s24),
              OverheadResultCard(outcome: result, units: units),
              if (result.route.passages.isNotEmpty) ...[
                title(l10n.plannerOverhead_sketch_title),
                OverheadRouteSketch(
                  sketch: OverheadSketch.layout(
                    result.route,
                    turnSeconds: result.turnSeconds,
                  ),
                  spans: result.route.passageSpans,
                  pastTurn: result.pastTurn,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  /// A new buddy starts like the active diver: their SAC, a 12 L cylinder
  /// at the same start pressure, and the plan's reserve.
  static OverheadBuddy _newBuddy(OverheadDiver? active, double? sac) =>
      OverheadBuddy(
        id: const Uuid().v4(),
        name: '',
        sacLitersPerMinute: active?.sacLitersPerMinute ?? sac ?? 20,
        cylinderLiters: 12,
        startBar: active?.startBar ?? 200,
        reserveBar: active?.floorBar ?? 50,
      );
}
