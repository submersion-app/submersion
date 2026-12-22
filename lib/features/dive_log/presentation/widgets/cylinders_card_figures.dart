import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/cylinder_sac.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_analysis_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Cylinders card's per-cylinder figures for [dive]: the stored dive's
/// when locked; in a sitting, the cylinders as the diver is editing them,
/// as their pressures and figure already are, so an unchanged cylinder reads
/// what it reads locked and an edited one reads its edit (issue #5308).
List<CylinderSac> watchCylinderSacs(
  WidgetRef ref,
  Dive dive, {
  required bool inSitting,
  required Map<String, List<TankPressurePoint>>? tankPressures,
}) {
  if (!inSitting) {
    return ref.watch(cylinderSacProvider(dive.id)).value ??
        const <CylinderSac>[];
  }
  final switches = ref.watch(gasSwitchesProvider(dive.id)).value;
  return ref
      .watch(gasAnalysisServiceProvider)
      .calculateCylinderSac(
        dive: dive,
        profile: dive.profile,
        gasSwitches: switches == null || switches.isEmpty ? null : switches,
        tankPressures: tankPressures == null || tankPressures.isEmpty
            ? null
            : tankPressures,
      );
}

/// A CCR cylinder's loop use as the Cylinders card shows it: litres per
/// minute when its size is known, else the pressure it lost per minute
/// (issue #1908), never both. Null off the loop.
String? loopUseRate(UnitFormatter units, CylinderSac? cylinder) {
  if (cylinder?.loopRate case final liters?) return units.formatRmv(liters);
  if (cylinder?.loopBarRate case final bar?) {
    return units.formatLoopPressureRate(bar);
  }
  return null;
}

/// The note under a cylinder whose transmitter stopped part way (issue
/// #5308): its readings say nothing about the rest of the dive, so the
/// figures read the start and end pressures, and the card says why they
/// disagree with the series. Null for any other cylinder.
Widget? partialSeriesNote(
  BuildContext context, {
  required String tankId,
  required CylinderSac? cylinderSac,
}) {
  final coverage = cylinderSac?.seriesCoverage;
  final usage = cylinderSac?.usageDuration;
  if (cylinderSac == null ||
      !cylinderSac.partialSeries ||
      coverage == null ||
      usage == null) {
    return null;
  }
  final theme = Theme.of(context);
  final minutes = usage.inSeconds / 60;
  return Text(
    context.l10n.diveLog_cylinders_partialSeries(
      '${(coverage * minutes).round()}',
      '${minutes.round()}',
    ),
    key: Key('tank-partial-series-$tankId'),
    style: theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );
}
