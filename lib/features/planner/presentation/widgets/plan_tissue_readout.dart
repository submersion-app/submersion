import 'dart:math' as math;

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
    this.contingency,
  });

  final PlanTissueProfile profile;

  final bool bailout;

  /// Names the previewed contingency [profile] is for; null for the plan.
  final String? contingency;

  @override
  ConsumerState<PlanTissueReadout> createState() => _PlanTissueReadoutState();
}

class _PlanTissueReadoutState extends ConsumerState<PlanTissueReadout> {
  // On phones the chart scrolls away before the tissue bars are visible.
  // Keep this selection local so it cannot pin the main chart cursor. It is
  // an index into the profile's samples: one step is one real reading.
  int? _selected;

  @override
  void didUpdateWidget(PlanTissueReadout oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Saving or renaming the plan recomputes the same dive.
    if (!widget.profile.sameTimelineAs(oldWidget.profile)) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final scrub = ref.watch(scrubTimeProvider);
    final chosen = scrub == null ? _selected : profile.indexAt(scrub);
    final index = chosen ?? profile.indexAt(profile.bottom.seconds.toDouble());
    final sample = chosen == null ? profile.bottom : profile.sampleAt(index);
    final steps = math.max(1, profile.samples.length - 1);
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
        Text(
          [
            ?widget.contingency,
            // A loop plan's Results show both ascents, so bailout values
            // are named at any time.
            if (widget.bailout || chosen == null) reference,
            position,
          ].join(' · '),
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
              child: SliderTheme(
                // A mark per sample would be noise, not a scale.
                data: SliderTheme.of(
                  context,
                ).copyWith(tickMarkShape: SliderTickMarkShape.noTickMark),
                child: Slider(
                  // Steps by sample, not by time: a share of a long dive
                  // steps over whole stops (10% a press on macOS and iOS).
                  value: index.toDouble(),
                  max: steps.toDouble(),
                  divisions: steps,
                  // Clamped: when the dive changes, the slider takes its new
                  // value while it still holds the old dive's callback.
                  semanticFormatterCallback: (value) => describe(
                    profile.sampleAt(
                      math.min(value.round(), profile.samples.length - 1),
                    ),
                  ),
                  onChanged: (value) =>
                      setState(() => _selected = value.round()),
                ),
              ),
            ),
            IconButton(
              tooltip: reference,
              onPressed: _selected == null
                  ? null
                  : () => setState(() => _selected = null),
              icon: const Icon(Icons.restore),
            ),
          ],
        ),
      ],
    );
  }
}
