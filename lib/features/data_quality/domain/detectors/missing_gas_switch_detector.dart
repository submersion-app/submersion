import 'package:collection/collection.dart';

import 'package:submersion/features/data_quality/domain/detectors/missing_gas_switches.dart';
import 'package:submersion/features/data_quality/domain/detectors/quality_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';

/// Gas switches the cylinder pressures show on an open-circuit dive that
/// logged none (issue #165): a diver who changes regulators without telling
/// the computer, or a computer that records no switches at all.
///
/// One finding per dive. Its `missingSwitches` can be written in one tap;
/// its `deepStarts` started deeper than their gas's MOD and are only named,
/// since a 50% bottle losing pressure at 40 m is worth seeing but is not a
/// switch to add on the diver's behalf. Its `unplacedRestart`, on a dive
/// with more than two cylinders, is a cylinder breathed again after a pause:
/// another was breathed in between, so no switch is offered at all. Dives
/// that logged a switch are left to the tank assignment detector's idle-tank
/// check.
class MissingGasSwitchDetector extends QualityDetector {
  const MissingGasSwitchDetector();

  @override
  String get id => 'missing_gas_switch';
  // v2: a dive the pressures show began on another cylinder than the
  // timeline's starts with a switch to it (#4335).
  // v3: an Avelo Hydrotank's pressure falls give no breathing starts
  // (#4657).
  // v4: a dive breathing an impossible mix is left alone (#4714), which
  // retires the too-deep starts a mix stored 100 times too high raised.
  // v5: a leaner cylinder breathed from the start starts the dive, no switch
  // is placed at the surface, and switches between cylinders on one gas are
  // info (#5611).
  @override
  int get version => 5;
  @override
  QualityCategory get category => QualityCategory.tank;

  @override
  List<QualityFinding> detect(DiveQualityContext ctx) {
    final missed = missedGasSwitches(ctx);
    if (missed.addable.isEmpty &&
        missed.deep.isEmpty &&
        missed.unplaced == null) {
      return const [];
    }
    // Switches between cylinders on one gas are real, but change neither
    // deco nor MOD: worth adding, not worth a warning (issue #5611).
    // Mixes within half a point are one gas, as a copied series' are. Only
    // the cylinders the switches leave and reach count: a stage carried
    // but never breathed changes nothing.
    final tanksById = {for (final t in breathingTanks(ctx.tanks)) t.id: t};
    final timelineStart = ctx.primarySamples.isEmpty
        ? null
        : startingTankOf(
            tanks: ctx.tanks,
            switches: ctx.gasSwitches,
            diveStart: ctx.primarySamples.first.t,
          )?.id;
    final involved = {
      ?timelineStart,
      ?missed.startingTankId,
      for (final m in missed.addable) m.tankId,
      ?missed.unplaced?.tankId,
    };
    final mixes = [
      for (final id in involved)
        if (tanksById[id] case final tank?) tank.gasMix,
    ];
    // A restart after a pause hides the cylinder breathed in between, whose
    // gas is unknown, so it is never one gas.
    // Judged on the spread of all the mixes, so the verdict does not hang
    // on which cylinder comes first: 31.6% and 32.4% are two gases however
    // they are listed, as the tank assignment check reads them.
    double spread(Iterable<double> values) =>
        values.isEmpty ? 0 : values.max - values.min;
    final oneGas =
        missed.deep.isEmpty &&
        missed.unplaced == null &&
        spread(mixes.map((m) => m.o2)) <= 0.5 &&
        spread(mixes.map((m) => m.he)) <= 0.5;
    return [
      make(
        ctx,
        severity: oneGas ? QualitySeverity.info : QualitySeverity.warning,
        params: {
          'missingSwitches': [
            for (final m in missed.addable) missedSwitchParams(m),
          ],
          'deepStarts': [
            for (final d in missed.deep)
              missedSwitchParams(d.start, mod: d.modMeters),
          ],
          if (missed.unplaced case final restart?)
            'unplacedRestart': missedSwitchParams(restart),
        },
      ),
    ];
  }
}
