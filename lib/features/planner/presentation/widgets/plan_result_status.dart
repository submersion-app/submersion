import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/presentation/providers/plan_background_results.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What a background plan result is doing, in words. Always text, so it
/// reaches a screen reader and never rests on dimming alone. Nothing for a
/// current result.
class PlanResultStatusText extends StatelessWidget {
  const PlanResultStatusText(this.status, {super.key});

  final PlanResultStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final text = switch (status) {
      PlanResultStatus.current => null,
      PlanResultStatus.updating => l10n.plannerCanvas_results_updating,
      PlanResultStatus.calculating => l10n.plannerCanvas_results_calculating,
      PlanResultStatus.failed => l10n.plannerCanvas_results_failed,
    };
    if (text == null) return const SizedBox.shrink();
    return Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(
        color: status == PlanResultStatus.failed
            ? theme.colorScheme.error
            : null,
      ),
    );
  }
}

/// A section built from a background plan result: its status above it, and
/// its figures dimmed while they are not the current answer.
class PlanResultSection<T extends Object> extends StatelessWidget {
  const PlanResultSection({
    super.key,
    required this.view,
    required this.builder,
  });

  final PlanResultView<T?> view;
  final Widget Function(T value) builder;

  @override
  Widget build(BuildContext context) {
    final value = view.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (view.isMarked)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: PlanResultStatusText(view.status),
          ),
        if (value != null)
          // Always here: adding it only while marked would rebuild the
          // content from scratch and drop its state and keyboard focus.
          Opacity(opacity: view.isMarked ? 0.5 : 1, child: builder(value)),
      ],
    );
  }
}

/// Says on the chart itself when its bailout picture is not current, or when
/// there is none to draw because no carried gas reaches the plan (#3961). It
/// is here, not on the mode toggle, because the fullscreen chart has no toggle
/// and a phone can scroll the toggle out of its strip.
class PlanChartBailoutStatus extends ConsumerWidget {
  const PlanChartBailoutStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = ref.watch(planChartBailoutProvider);
    // The previewed deviation's bailout speaks when the plan's has nothing
    // to say (#5020).
    final preview = ref.watch(planChartBailoutPreviewProvider);
    final status = base.status ?? (base.gasGap == null ? preview.status : null);
    final gap = base.gasGap ?? (base.status == null ? preview.gasGap : null);
    if (status == null && gap == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(10),
        ),
        child: status != null
            ? PlanResultStatusText(status)
            : Text(
                bailoutGasGapMessage(
                  context.l10n,
                  ref.watch(unitFormatterProvider),
                  depthMeters: gap!.depthMeters,
                  deepestModMeters: gap.deepestModMeters,
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
      ),
    );
  }
}
