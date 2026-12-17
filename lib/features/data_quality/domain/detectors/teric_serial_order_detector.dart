import 'package:submersion/features/data_quality/domain/detectors/quality_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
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
      for (final download in _downloadsOf(tank, ctx)) {
        final corrected = download.corrections[stored];
        if (corrected == null) continue;
        tanks[tank.id] = corrected;
        serials[stored] = corrected;
        computer ??= download.computerId;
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

  /// The Teric downloads [tank] may have come from, read off the raw source
  /// rows rather than the collapsed [DiveQualityContext.sources]: the row it
  /// names; else, for a tank naming no computer, the primary (an
  /// unattributed tank is the primary's, v251), and none on a dive without
  /// one; else the rows of the computer it names, or, when that computer has
  /// no source here at all (an older import that filled the tank's computer
  /// but not the source's), the rows naming no computer. A Perdix tank beside
  /// a Teric download thus reads only the Perdix's own transmitter.
  static Iterable<TericSourceSerials> _downloadsOf(
    DiveTank tank,
    DiveQualityContext ctx,
  ) {
    final downloads = ctx.tericSerialCorrections;
    final sourceId = tank.sourceId;
    if (sourceId != null) return [?downloads[sourceId]];
    final computerId = tank.computerId;
    if (computerId == null) return downloads.values.where((d) => d.isPrimary);
    final named = downloads.values.where((d) => d.computerId == computerId);
    if (named.isNotEmpty) return named;
    if (ctx.sources.any((s) => s.computerId == computerId)) return const [];
    return downloads.values.where((d) => d.computerId == null);
  }
}
