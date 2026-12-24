import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/trips/domain/entities/trip_cylinder.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder_event.dart';

/// A dive tank breathed from one of the trip's slots, as the record reads
/// it: the lean facts plus the diver, the site and the tank's size.
/// [entryTime] is wall-clock-as-UTC, the frame every dive time uses.
class TripGasRecordTank extends Equatable {
  const TripGasRecordTank({
    required this.tankId,
    required this.diveId,
    required this.entryTime,
    this.diverId,
    this.diverName,
    this.siteName,
    this.tankOrder = 0,
    this.volume,
    this.startPressure,
    this.endPressure,
    this.gasMix = const GasMix(),
    required this.tripCylinderId,
    this.breathing = true,
    this.measuresGasUse = true,
  });

  final String tankId;
  final String diveId;
  final DateTime entryTime;
  final String? diverId;
  final String? diverName;
  final String? siteName;
  final int tankOrder;

  /// Water volume in litres.
  final double? volume;
  final double? startPressure;
  final double? endPressure;
  final GasMix gasMix;
  final String tripCylinderId;

  /// Whether the tank holds breathing gas. A suit inflation bottle does not
  /// (issue #4243): its fills and analysis stay on the record, but it adds
  /// no litres breathed.
  final bool breathing;

  /// Whether the fall in the tank's pressure is the gas breathed from it.
  /// An Avelo Hydrotank's is not, since its pressure rises with the water
  /// pumped in (issue #4657): it adds no litres, and, being breathed, its
  /// dive is left out of the slot's total.
  final bool measuresGasUse;

  @override
  List<Object?> get props => [
    tankId,
    diveId,
    entryTime,
    diverId,
    diverName,
    siteName,
    tankOrder,
    volume,
    startPressure,
    endPressure,
    gasMix,
    tripCylinderId,
    breathing,
    measuresGasUse,
  ];
}

/// A tank on one of the trip's dives that breathes from no slot of the
/// trip: the record's gaps.
class TripUnlinkedTank extends Equatable {
  const TripUnlinkedTank({
    required this.tankId,
    required this.diveId,
    required this.entryTime,
    this.diverId,
    this.diverName,
    this.siteName,
    this.tankNumber = 1,
    this.computerId,
    this.sourceId,
    this.sharedComputerIds,
  });

  final String tankId;
  final String diveId;
  final DateTime entryTime;
  final String? diverId;
  final String? diverName;
  final String? siteName;

  /// The cylinder's number on its dive's page, from 1 (issue #5806).
  final int tankNumber;

  /// The computer the tank row came from; null is the dive's primary
  /// source. On a dive from two computers it tells their rows apart.
  final String? computerId;

  /// The data source the tank row came from (v251); null is the dive's
  /// primary source. Tells apart two sources that name no computer.
  final String? sourceId;

  /// The other computers that recorded the same cylinder
  /// (`dive_tanks.shared_computer_ids`), so the row names every computer and
  /// not only the one whose download it was stored under (issue #5804).
  final List<String>? sharedComputerIds;

  @override
  List<Object?> get props => [
    tankId,
    diveId,
    entryTime,
    diverId,
    diverName,
    siteName,
    tankNumber,
    computerId,
    sourceId,
    sharedComputerIds,
  ];
}

/// One row of the record: a tank, its slot, and the fill in effect when the
/// dive started.
class TripGasRecordRow extends Equatable {
  const TripGasRecordRow({
    required this.tank,
    required this.cylinder,
    required this.bottleLabel,
    this.fill,
    this.fillPressure,
    this.litres,
  });

  final TripGasRecordTank tank;
  final TripCylinder cylinder;

  /// The bottle the slot held (the slot's own label when no fill named one).
  final String bottleLabel;
  final TripCylinderEvent? fill;

  /// The fill's reading, else the slot's working pressure; null with no
  /// fill before the dive.
  final double? fillPressure;

  /// Gas breathed in free litres; null when the tank has no volume or a
  /// pressure is missing.
  final double? litres;

  /// The bottle a fill named, or null when [bottleLabel] is only the slot's
  /// label, which the board's lines leave out the same way.
  String? get namedBottle => bottleLabel == cylinder.label ? null : bottleLabel;

  GasMix? get orderedMix => fill?.orderedMix;
  GasMix? get analyzedMix => fill?.analyzedMix;
  String? get diveCenterId => fill?.diveCenterId;

  @override
  List<Object?> get props => [
    tank,
    cylinder,
    bottleLabel,
    fill,
    fillPressure,
    litres,
  ];
}

/// One slot's totals.
class TripGasRecordSlotTotal extends Equatable {
  const TripGasRecordSlotTotal({
    required this.cylinder,
    required this.dives,
    this.litres,
    required this.leftOut,
  });

  final TripCylinder cylinder;

  /// Distinct dives that breathed from the slot.
  final int dives;

  /// Litres over the rows that have a figure; null when no row has one, so
  /// an unmeasured slot never reads as 0 L.
  final double? litres;

  /// Distinct dives with a row that has no figure, left out of [litres]
  /// (counted as dives, as the header says).
  final int leftOut;

  @override
  List<Object?> get props => [cylinder, dives, litres, leftOut];
}

/// The trip's gas record (spec "Phase 3 gas record").
class TripGasRecord extends Equatable {
  const TripGasRecord({
    required this.rows,
    required this.slots,
    required this.fillsLogged,
    required this.costs,
    required this.packageFills,
    required this.unlinked,
    required this.multipleDivers,
  });

  final List<TripGasRecordRow> rows;
  final List<TripGasRecordSlotTotal> slots;
  final int fillsLogged;

  /// Non-package fill costs by currency, largest first.
  final List<MapEntry<String, double>> costs;
  final int packageFills;
  final List<TripUnlinkedTank> unlinked;

  /// More than one diver logged the tanks, so each row names its diver.
  final bool multipleDivers;

  @override
  List<Object?> get props => [
    rows,
    slots,
    fillsLogged,
    [for (final c in costs) '${c.key}:${c.value}'],
    packageFills,
    unlinked,
    multipleDivers,
  ];
}
