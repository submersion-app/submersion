import 'package:submersion/features/data_quality/domain/detectors/quality_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// A downloaded tank reports a transmitter serial the diver has not assigned
/// to a cylinder, so its size and role came from the default preset (issue
/// #1365). Since #3676 a download registers every serial it sees, so the
/// test is "not set up" (unconfigured, or naming no cylinder), not "not
/// registered". Informational: the repair opens the transmitter's item.
class UnknownTransmitterDetector extends QualityDetector {
  const UnknownTransmitterDetector();

  @override
  String get id => 'unknown_transmitter';

  /// 2: library scans now run this check (#2870). The bump shows the
  /// inbox's new-checks banner, so the diver runs the library scan that
  /// brings back the findings earlier scans retired.
  /// 3: "set up" replaces "registered" (#3676), so a transmitter with no
  /// cylinder is found again.
  @override
  int get version => 3;
  @override
  QualityCategory get category => QualityCategory.tank;

  @override
  List<QualityFinding> detect(DiveQualityContext ctx) {
    final out = <QualityFinding>[];
    final seen = <String>{};
    final ordered = [...ctx.tanks]..sort((a, b) => a.order.compareTo(b.order));
    for (final tank in ordered) {
      final serial = normalizeTransmitterSerial(tank.transmitterSerial);
      if (serial == null || ctx.knownTransmitterSerials.contains(serial)) {
        continue;
      }
      if (!seen.add(serial)) continue;
      out.add(
        make(
          ctx,
          // As stored, zeros kept: a finding dismissed before 076287 read
          // as 76287 (issue #3367) keeps its id.
          discriminator: tank.transmitterSerial!.trim(),
          severity: QualitySeverity.info,
          params: {'serial': serial, 'tankId': tank.id},
        ),
      );
    }
    return out;
  }
}
