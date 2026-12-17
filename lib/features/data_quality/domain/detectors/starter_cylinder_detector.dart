import 'package:submersion/features/data_quality/domain/detectors/quality_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/services/starter_cylinder.dart';

/// Flags the cylinder the new-dive form added to a dive that the diver never
/// touched, when the dive computers that later read the dive recorded none
/// of its gas (issue #5798). A merge of a download into a hand-logged or
/// planned dive kept every stored cylinder until then, so such a placeholder
/// still stands beside the computer's cylinders on older dives and feeds gas
/// consumption, cylinder statistics and the gas analyses.
///
/// Nothing is removed on a scan: the finding offers the removal, so the
/// diver confirms it. A dive whose computers left no cylinder of their own
/// is never flagged, nor one without the diver's default tank settings.
/// A cylinder that names a computer is that computer's, never a
/// placeholder.
class StarterCylinderDetector extends QualityDetector {
  const StarterCylinderDetector();

  @override
  String get id => 'starter_cylinder';
  @override
  int get version => 1;
  @override
  QualityCategory get category => QualityCategory.tank;

  @override
  List<QualityFinding> detect(DiveQualityContext ctx) {
    final unclaimed = {
      for (final tank in unclaimedStarterCylinders(ctx.tanks, [
        for (final tank in ctx.tanks)
          if (isComputerReadCylinder(tank)) tank.gasMix,
      ], ctx.starterCylinder))
        tank.id,
    };
    // A cylinder a gas switch names was breathed by the diver's own account.
    unclaimed.removeAll({for (final sw in ctx.gasSwitches) sw.tankId});
    if (unclaimed.isEmpty) return const [];
    final ordered = [...ctx.tanks]..sort((a, b) => a.order.compareTo(b.order));
    return [
      for (final (position, tank) in ordered.indexed)
        if (unclaimed.contains(tank.id))
          make(
            ctx,
            discriminator: 'tank:${tank.id}',
            severity: QualitySeverity.warning,
            params: {
              'tankId': tank.id,
              // The number the dive page shows, as the other cylinder
              // findings store it: a merge leaves gaps in the stored order.
              'tankPosition': position,
            },
          ),
    ];
  }
}
