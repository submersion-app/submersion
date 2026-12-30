import 'package:flutter/material.dart';

import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_pressure_bar_chart.dart';
import 'package:submersion/features/planner/domain/entities/plan_tissue_profile.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_kit.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Only this section follows the cursor. Scrubbing never reruns the solver.
class PlanTissueReadout extends ConsumerStatefulWidget {
  const PlanTissueReadout({
    super.key,
    required this.profile,
    required this.bailout,
  });

  final PlanTissueProfile profile;

  final bool bailout;

  @override
  ConsumerState<PlanTissueReadout> createState() => _PlanTissueReadoutState();
}

class _PlanTissueReadoutState extends ConsumerState<PlanTissueReadout> {
  // On phones the chart scrolls away before the tissue bars are visible.
  // Keep this selection local so it cannot pin the main chart cursor.
  double? _selectedTime;

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final cursor = ref.watch(scrubTimeProvider) ?? _selectedTime;
    final sample = profile.at(cursor);
    final end = profile.samples.last.seconds.toDouble();
    final units = ref.watch(unitFormatterProvider);
    final l10n = context.l10n;
    String describe(PlanTissueSample point) {
      final seconds = point.seconds;
      final time =
          '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
      return l10n.diveLog_edit_gasSwitches_pickReadout(
        time,
        units.formatDepth(point.depth),
      );
    }

    final position = describe(sample);
    final reference = widget.bailout
        ? l10n.plannerCanvas_chartMode_bailout
        : l10n.diveLog_detail_stat_bottomTime;
    // The logged-dive bar chart and GF getters only need tensions and
    // pressures. Keep this adapter local: no schedule is calculated here.
    final status = DecoStatus(
      compartments: sample.state.compartments,
      gfLow: profile.gfLow,
      gfHigh: profile.gfHigh,
      currentDepthMeters: sample.depth,
      ambientPressureBar: profile.environment.pressureAtDepth(sample.depth),
      surfacePressureBar: profile.environment.surfacePressureBar,
      ndlSeconds: 0,
      ttsSeconds: 0,
      ceilingMeters: 0,
      decoStops: const [],
    );
    final leading = status.gf99LeadingCompartmentNumber;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlanSectionHeader(l10n.diveDetailSection_tissueLoading_name),
        Text(
          cursor == null ? '$reference · $position' : position,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: Spacing.s8),
        Wrap(
          spacing: Spacing.s8,
          runSpacing: Spacing.s8,
          children: [
            PlanStatTile(
              label: l10n.diveLog_deco_label_gf99,
              value: '${status.gf99.toStringAsFixed(0)}%',
            ),
            PlanStatTile(
              label: l10n.diveLog_deco_label_surfGf,
              value: '${status.surfGf.toStringAsFixed(0)}%',
            ),
          ],
        ),
        const SizedBox(height: Spacing.s8),
        Text(
          l10n.surfaceInterval_tissueRecovery_leadingCompartment(leading),
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: Spacing.s8),
        TissuePressureBarChart(
          status: status,
          leadingIndex: leading - 1,
          highlightedIndex: leading - 1,
        ),
        Row(
          children: [
            Expanded(
              child: Slider(
                // Keep sub-sample keyboard steps so repeated arrows advance
                // even when a short dive has widely spaced samples.
                value: (cursor ?? sample.seconds.toDouble()).clamp(0.0, end),
                max: end,
                semanticFormatterCallback: (time) => describe(profile.at(time)),
                onChanged: (time) => setState(() => _selectedTime = time),
              ),
            ),
            IconButton(
              tooltip: reference,
              onPressed: _selectedTime == null
                  ? null
                  : () => setState(() => _selectedTime = null),
              icon: const Icon(Icons.restore),
            ),
          ],
        ),
      ],
    );
  }
}
