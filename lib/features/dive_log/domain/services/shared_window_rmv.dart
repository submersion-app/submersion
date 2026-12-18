import 'package:collection/collection.dart';

import 'package:submersion/features/dive_log/domain/entities/cylinder_sac.dart';

/// The diver's RMV over the breathing time [cylinder] shares with other
/// cylinders of [cylinders], in L/min: the sum of the RMVs of every cylinder
/// breathed over exactly its windows, itself included (issue #5810).
///
/// A sidemount pair, or independent doubles, breathed in turns with no
/// switch to tell the turns apart share one window (see `tankUsageWindows`),
/// so each cylinder's [CylinderSac.rmv] is its gas over the pair's time: a
/// share of what the diver breathed, not a rate of its own. The Cylinders
/// card shows it against this total.
///
/// Null when no other cylinder shares the windows, when the windows stand in
/// for a recorded duration ([CylinderSac.usageFromRecordedDuration], which
/// says how long but not when), or when any cylinder on them has no RMV, so
/// the total would leave its gas out.
double? sharedWindowRmv(CylinderSac cylinder, List<CylinderSac> cylinders) {
  bool placed(CylinderSac c) =>
      c.usageWindows.isNotEmpty && !c.usageFromRecordedDuration;
  if (!placed(cylinder)) return null;
  const windowsEqual = ListEquality<({int start, int end})>();
  final sharing = [
    for (final c in cylinders)
      if (placed(c) &&
          windowsEqual.equals(c.usageWindows, cylinder.usageWindows))
        c,
  ];
  if (!sharing.any((c) => c.tankId != cylinder.tankId)) return null;
  var total = 0.0;
  for (final c in sharing) {
    final rmv = c.rmv;
    if (rmv == null) return null;
    total += rmv;
  }
  return total;
}
