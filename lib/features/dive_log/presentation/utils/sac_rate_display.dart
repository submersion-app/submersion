import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';

/// Turns a segment's bar/min rate into what the Gas consumption by segment
/// card shows for the lane in view.
///
/// Every rate here is a segment's `sacRate`, in bar/min at surface. An entry
/// reads in volume units only in the RMV lane and only when [volumeFor]
/// knows what a bar of its cylinder holds; otherwise it stays in pressure
/// units, because a volume borrowed from another cylinder would be wrong.
///
/// Nothing rescales a segment: segments split the cylinders' logged drops,
/// so they already add up to the dive's gas used and average to its rate
/// (issue #5308).
class SacRateDisplay {
  final UnitFormatter units;
  final GasConsumptionLane lane;

  /// Litres at 1 bar that one bar of the entry with this tank id holds,
  /// under the gas model: the cylinder's volume for ideal gas, a little less
  /// for real gas at diving pressures. A null id is the reference cylinder
  /// the pressure lane is expressed in.
  final double? Function(String? tankId) volumeFor;

  const SacRateDisplay({
    required this.units,
    required this.lane,
    required this.volumeFor,
  });

  /// Whether an entry on [tankId] reads in volume units.
  bool readsInVolume(String? tankId) =>
      lane == GasConsumptionLane.rmv && volumeFor(tankId) != null;

  /// The rate with its unit, such as `14.3 L/min`.
  String format(double sacRate, {String? tankId}) {
    return readsInVolume(tankId)
        ? units.formatRmv(sacRate * volumeFor(tankId)!)
        : units.formatSac(sacRate);
  }

  /// The unit a column heading names for entries on [tankIds]: the volume
  /// unit if any of them reads in it.
  String unit(Iterable<String?> tankIds) =>
      tankIds.any(readsInVolume) ? units.rmvSymbol : units.sacSymbol;

  /// The average of [segments] for a cell under a heading of [headingUnit]:
  /// the bare number, or the number with its own unit on an entry that reads
  /// differently from its column.
  String cell(List<SacSegment> segments, {required String headingUnit}) {
    final inVolume = segments.map((s) => s.tankId).every(readsInVolume);
    if ((inVolume ? units.rmvSymbol : units.sacSymbol) != headingUnit) {
      return formatAverage(segments);
    }
    final value = averageRate(segments);
    return inVolume
        ? formatFixedForDisplay(units.convertRmv(value), units.rmvDecimals)
        : formatFixedForDisplay(units.convertSac(value), units.sacDecimals);
  }

  /// The rate on a scale shared with every entry on [among], for sizing bars
  /// and averaging: the displayed volume rate if all of them convert, else
  /// bar/min for all, since the two scales can't be compared.
  double comparable(
    double sacRate, {
    String? tankId,
    required Iterable<String?> among,
  }) {
    return among.every(readsInVolume) ? sacRate * volumeFor(tankId)! : sacRate;
  }

  /// Formats a [comparable] value for entries on [among].
  String formatComparable(double value, {required Iterable<String?> among}) =>
      among.every(readsInVolume)
      ? units.formatRmv(value)
      : units.formatSac(value);

  /// A [comparable] value in the units [formatComparable] writes it in.
  double displayComparable(double value, {required Iterable<String?> among}) =>
      among.every(readsInVolume)
      ? units.convertRmv(value)
      : units.convertSac(value);

  /// The decimals [formatComparable] writes for entries on [among].
  int comparableDecimals(Iterable<String?> among) =>
      among.every(readsInVolume) ? units.rmvDecimals : units.sacDecimals;

  /// The unit [formatComparable] writes for entries on [among].
  String comparableUnit(Iterable<String?> among) =>
      among.every(readsInVolume) ? units.rmvSymbol : units.sacSymbol;

  /// The mean of [segments], as a [comparable] value among [among], which
  /// defaults to their own cylinders. Each stretch converts with its own
  /// cylinder, since a phase can span a gas switch.
  ///
  /// Weighted by breathing minutes times ambient pressure where every
  /// segment records them: the gas of the whole over the time and depth of
  /// the whole, which is the dive's own rate when the segments cover it
  /// (issue #5308). Otherwise by duration.
  double averageRate(List<SacSegment> segments, {Iterable<String?>? among}) {
    final tankIds = among ?? segments.map((s) => s.tankId);
    final byExposure = segments.every((s) => s.exposureBarMinutes != null);
    double weight(SacSegment s) =>
        byExposure ? s.exposureBarMinutes! : s.durationSeconds.toDouble();
    final total = segments.fold(0.0, (sum, s) => sum + weight(s));
    if (total <= 0) return 0;
    final weighted = segments.fold(
      0.0,
      (sum, s) =>
          sum +
          comparable(s.sacRate, tankId: s.tankId, among: tankIds) * weight(s),
    );
    return weighted / total;
  }

  /// [averageRate] of [segments] with its unit.
  String formatAverage(List<SacSegment> segments) => formatComparable(
    averageRate(segments),
    among: segments.map((s) => s.tankId),
  );

  /// The gas [segments] drew, on a scale shared with every entry on [among],
  /// which defaults to their own cylinders: liters if all of them read in
  /// volume, else bar. Each stretch converts with its own cylinder.
  double gasUsed(List<SacSegment> segments, {Iterable<String?>? among}) {
    final inVolume = (among ?? segments.map((s) => s.tankId)).every(
      readsInVolume,
    );
    return segments.fold(
      0.0,
      (sum, s) =>
          sum +
          (inVolume ? s.gasConsumed * volumeFor(s.tankId)! : s.gasConsumed),
    );
  }

  /// [gasUsed] of [segments] with its unit, such as `260 L` or `30 bar`.
  ///
  /// Stretches on several cylinders that can't all be read in volume give
  /// `--`: their pressure drops are on cylinders of different sizes, so no
  /// sum of them means anything.
  String formatGasUsed(List<SacSegment> segments) {
    final tankIds = segments.map((s) => s.tankId);
    if (!canShare(tankIds)) return units.formatPressure(null);
    final value = gasUsed(segments);
    return tankIds.every(readsInVolume)
        ? units.formatVolume(value)
        : units.formatPressure(value);
  }

  /// Whether the gas used by entries on [among] adds up to a whole that each
  /// can be a share of: in volume, or in pressure from one cylinder, since bar
  /// from two cylinders of unknown size can't be added.
  bool canShare(Iterable<String?> among) =>
      among.every(readsInVolume) || among.toSet().length <= 1;
}
