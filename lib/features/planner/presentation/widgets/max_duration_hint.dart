import 'package:flutter/material.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/services/max_segment_duration.dart';
import 'package:submersion/features/planner/presentation/providers/max_segment_duration_provider.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The longest duration the segment in the editor can take before a gas
/// limit is reached, with an Apply button (#5426). Nothing for a segment that
/// does not hold time at its depth.
class MaxDurationHint extends ConsumerWidget {
  const MaxDurationHint({
    super.key,
    required this.request,
    required this.currentMinutes,
    required this.onApply,
  });

  /// The segment as the fields describe it now; null while they cannot be
  /// read or the segment holds no time.
  final MaxDurationRequest? request;

  /// The duration field's value, to leave Apply off when it already holds
  /// the maximum.
  final int currentMinutes;

  final ValueChanged<int> onApply;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = this.request;
    if (request == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final result = ref.watch(maxSegmentDurationProvider(request));
    final Widget child = switch (result) {
      AsyncData(:final value) => _Result(
        result: value,
        currentMinutes: currentMinutes,
        onApply: onApply,
      ),
      AsyncError() => Text(l10n.divePlanner_maxDuration_failed, style: muted),
      _ => Text(l10n.divePlanner_maxDuration_computing, style: muted),
    };
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s8),
      child: child,
    );
  }
}

class _Result extends ConsumerWidget {
  const _Result({
    required this.result,
    required this.currentMinutes,
    required this.onApply,
  });

  final MaxSegmentDuration result;
  final int currentMinutes;
  final ValueChanged<int> onApply;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final muted = small?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final tanks = ref.watch(divePlanNotifierProvider.select((s) => s.tanks));
    String limitText(SegmentGasBreach breach) {
      // The team's worst case is no cylinder's.
      if (breach.limit == SegmentGasLimit.overheadWorstCase) {
        return gasLimitName(l10n, breach.limit);
      }
      final tank = tanks.where((t) => t.id == breach.tankId).firstOrNull;
      final cylinder = tank == null
          ? '--'
          : (tank.name ?? tank.gasMix.localizedName(l10n));
      return l10n.divePlanner_maxDuration_limitOn(
        gasLimitName(l10n, breach.limit),
        cylinder,
      );
    }

    switch (result.status) {
      case MaxSegmentDurationStatus.notApplicable:
        return const SizedBox.shrink();
      case MaxSegmentDurationStatus.unknown:
        return Text(l10n.divePlanner_maxDuration_unknown, style: muted);
      case MaxSegmentDurationStatus.alreadyExceeded:
        final error = theme.colorScheme.error;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber, size: 16, color: error),
            const SizedBox(width: Spacing.s6),
            Expanded(
              child: Text(
                l10n.divePlanner_maxDuration_exceeded(limitText(result.limit!)),
                style: small?.copyWith(color: error),
              ),
            ),
          ],
        );
      case MaxSegmentDurationStatus.noLimit:
      case MaxSegmentDurationStatus.found:
        final max = result.maxMinutes!;
        // The field already holds more than fits: said as a warning, with
        // the shorter maximum to apply.
        final tooLong =
            result.status == MaxSegmentDurationStatus.found &&
            max < currentMinutes;
        final error = theme.colorScheme.error;
        final label = result.status != MaxSegmentDurationStatus.found
            ? l10n.divePlanner_maxDuration_noLimit('$max')
            : tooLong
            ? l10n.divePlanner_maxDuration_tooLong(
                '$max',
                limitText(result.limit!),
              )
            : l10n.divePlanner_maxDuration_found(
                '$max',
                limitText(result.limit!),
              );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (tooLong) ...[
                  Icon(Icons.warning_amber, size: 16, color: error),
                  const SizedBox(width: Spacing.s6),
                ],
                Expanded(
                  child: Text(
                    label,
                    style: tooLong ? small?.copyWith(color: error) : small,
                  ),
                ),
                if (result.status == MaxSegmentDurationStatus.found)
                  TextButton(
                    onPressed: max == currentMinutes
                        ? null
                        : () => onApply(max),
                    child: Text(l10n.divePlanner_maxDuration_apply),
                  ),
              ],
            ),
            if (result.notes.isNotEmpty)
              Text(
                l10n.divePlanner_maxDuration_notes(
                  result.notes.map((n) => noteName(l10n, n)).join(', '),
                ),
                style: muted,
              ),
          ],
        );
    }
  }
}

/// A gas limit's name as the hint prints it.
String gasLimitName(AppLocalizations l10n, SegmentGasLimit limit) =>
    switch (limit) {
      SegmentGasLimit.gasOut => l10n.divePlanner_maxDuration_limitGasOut,
      SegmentGasLimit.minGas => l10n.divePlanner_maxDuration_limitMinGas,
      SegmentGasLimit.overheadWorstCase =>
        l10n.divePlanner_maxDuration_limitWorstCase,
      SegmentGasLimit.turnPressure => l10n.divePlanner_maxDuration_limitTurn,
      SegmentGasLimit.reserve => l10n.divePlanner_maxDuration_limitReserve,
      SegmentGasLimit.bailoutReserve =>
        l10n.divePlanner_maxDuration_limitBailoutReserve,
    };

/// A note's name as the hint prints it.
String noteName(AppLocalizations l10n, MaxDurationNote note) => switch (note) {
  MaxDurationNote.cnsCritical => l10n.divePlanner_maxDuration_noteCnsCritical,
  MaxDurationNote.cnsHigh => l10n.divePlanner_maxDuration_noteCnsWarning,
  MaxDurationNote.otuHigh => l10n.divePlanner_maxDuration_noteOtu,
  MaxDurationNote.esotHigh => l10n.divePlanner_maxDuration_noteEsot,
  MaxDurationNote.decompression => l10n.divePlanner_maxDuration_noteDeco,
};
