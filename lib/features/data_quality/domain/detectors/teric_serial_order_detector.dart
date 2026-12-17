import 'package:submersion/features/data_quality/domain/detectors/quality_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// A Shearwater Teric tank carries its transmitter serial with the digit
/// pairs reversed (issue #5782): the old parser stored the transmitter
/// labelled 180777 as 770718. A Perdix or Petrel on the same transmitter
/// named it 180777, so a consolidated dive kept the cylinder twice, and the
/// registry knew the transmitter by the wrong number.
///
/// One finding per dive, naming each affected tank and the serial it should
/// carry. Its repair corrects the serials on every dive it was found on,
/// re-keys the registry entries and merges the cylinders that then share a
/// serial.
class TericSerialOrderDetector extends QualityDetector {
  const TericSerialOrderDetector();

  @override
  String get id => 'teric_serial_order';

  @override
  int get version => 1;

  @override
  QualityCategory get category => QualityCategory.tank;

  @override
  List<QualityFinding> detect(DiveQualityContext ctx) {
    if (ctx.tericSerialCorrections.isEmpty) return const [];
    // An unattributed tank belongs to the primary source (v251).
    final primaryComputer = ctx.sources
        .where((s) => s.isPrimary)
        .firstOrNull
        ?.computerId;
    final ordered = [...ctx.tanks]..sort((a, b) => a.order.compareTo(b.order));
    final tanks = <String, String>{};
    final serials = <String, String>{};
    String? computer;
    for (final tank in ordered) {
      final stored = normalizeTransmitterSerial(tank.transmitterSerial);
      if (stored == null) continue;
      final key = tank.computerId ?? primaryComputer ?? '';
      final corrected = ctx.tericSerialCorrections[key]?[stored];
      if (corrected == null) continue;
      tanks[tank.id] = corrected;
      serials[stored] = corrected;
      computer ??= key;
    }
    if (tanks.isEmpty) return const [];
    return [
      make(
        ctx,
        computerId: computer == '' ? null : computer,
        severity: QualitySeverity.warning,
        params: {'tanks': tanks, 'serials': serials},
      ),
    ];
  }
}
