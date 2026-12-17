import 'package:submersion/features/data_quality/domain/detectors/quality_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// A Shearwater Teric tank carries its transmitter serial with the digit
/// pairs reversed (issue #5782): the old parser stored the transmitter
/// labelled 180777 as 770718. A Perdix or Petrel on the same transmitter
/// named it 180777, so a consolidated dive kept the cylinder twice, and the
/// registry knew the transmitter by the wrong number.
///
/// One finding per dive, naming each affected tank and the serial it should
/// carry, read only off the download the tank came from. A tank already on
/// the label serial raises none: a registry entry under the reversed number
/// could as well be a real transmitter with that label, which the raw bytes
/// cannot tell apart. The repair corrects the serials on every dive the
/// check found, re-keys the registry entries and merges the cylinders that
/// then share a serial.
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
    final ordered = [...ctx.tanks]..sort((a, b) => a.order.compareTo(b.order));
    final tanks = <String, String>{};
    final serials = <String, String>{};
    String? computer;
    for (final tank in ordered) {
      final stored = normalizeTransmitterSerial(tank.transmitterSerial);
      if (stored == null) continue;
      for (final source in _ownersOf(tank, ctx.sources)) {
        final corrected = ctx.tericSerialCorrections[source.id]?[stored];
        if (corrected == null) continue;
        tanks[tank.id] = corrected;
        serials[stored] = corrected;
        computer ??= source.computerId;
        break;
      }
    }
    if (tanks.isEmpty) return const [];
    return [
      make(
        ctx,
        computerId: computer,
        severity: QualitySeverity.warning,
        params: {'tanks': tanks, 'serials': serials},
      ),
    ];
  }

  /// The sources [tank] may have come from, most certain first: the source
  /// it names; else, for a tank naming no computer, the primary source (an
  /// unattributed tank is the primary's, v251), and none on a dive without
  /// one; else the sources of the computer it names, or, when that computer
  /// has none here (an older import that filled the tank's computer but not
  /// the source's), the sources naming no computer. A Perdix tank beside a
  /// Teric download thus reads only the Perdix's own transmitter.
  static Iterable<DiveDataSource> _ownersOf(
    DiveTank tank,
    List<DiveDataSource> sources,
  ) {
    final sourceId = tank.sourceId;
    if (sourceId != null) return sources.where((s) => s.id == sourceId);
    final computerId = tank.computerId;
    if (computerId == null) return sources.where((s) => s.isPrimary).take(1);
    final named = sources.where((s) => s.computerId == computerId);
    return named.isNotEmpty
        ? named
        : sources.where((s) => s.computerId == null);
  }
}
