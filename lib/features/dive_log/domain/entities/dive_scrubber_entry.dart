import 'package:equatable/equatable.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';

/// A dive's gas class in the scrubber, poorest first.
enum DiveScrubberGas {
  air,
  nitrox,
  trimix;

  /// The tick for a dive of [gas], its class from its bottom gas (issue
  /// #5510), as Insights and the `gas` query field read it: a deco or stage
  /// bottle does not make an air dive nitrox. Null when no cylinder names the
  /// dive.
  static DiveScrubberGas? ofClass(DiveGasClass? gas) => switch (gas) {
    DiveGasClass.air => air,
    DiveGasClass.nitrox => nitrox,
    DiveGasClass.trimix => trimix,
    null => null,
  };
}

/// One dive in the scrubber index: just what the scrubber's value and
/// markers read, in list order.
class DiveScrubberEntry extends Equatable {
  const DiveScrubberEntry({
    required this.id,
    required this.sortTimestamp,
    this.tripId,
    this.tripName,
    this.diveNumber,
    this.siteName,
    this.maxDepth,
    this.bottomTime,
    this.rating,
    this.isFavorite = false,
    this.gas,
  });

  final String id;
  final String? tripId;
  final String? tripName;

  /// Entry time, or dive time when there is none, as a wall clock in epoch
  /// milliseconds flagged UTC, like `DiveSummary.sortTimestamp`.
  final int sortTimestamp;
  final int? diveNumber;
  final String? siteName;
  final double? maxDepth;
  final Duration? bottomTime;
  final int? rating;
  final bool isFavorite;

  /// Null when the dive has no tank.
  final DiveScrubberGas? gas;

  DateTime get dateTime =>
      DateTime.fromMillisecondsSinceEpoch(sortTimestamp, isUtc: true);

  DiveScrubberEntry copyWith({
    String? id,
    int? sortTimestamp,
    String? tripId,
    String? tripName,
    int? diveNumber,
    String? siteName,
    double? maxDepth,
    Duration? bottomTime,
    int? rating,
    bool? isFavorite,
    DiveScrubberGas? gas,
  }) => DiveScrubberEntry(
    id: id ?? this.id,
    sortTimestamp: sortTimestamp ?? this.sortTimestamp,
    tripId: tripId ?? this.tripId,
    tripName: tripName ?? this.tripName,
    diveNumber: diveNumber ?? this.diveNumber,
    siteName: siteName ?? this.siteName,
    maxDepth: maxDepth ?? this.maxDepth,
    bottomTime: bottomTime ?? this.bottomTime,
    rating: rating ?? this.rating,
    isFavorite: isFavorite ?? this.isFavorite,
    gas: gas ?? this.gas,
  );

  @override
  List<Object?> get props => [
    id,
    tripId,
    tripName,
    sortTimestamp,
    diveNumber,
    siteName,
    maxDepth,
    bottomTime,
    rating,
    isFavorite,
    gas,
  ];
}
