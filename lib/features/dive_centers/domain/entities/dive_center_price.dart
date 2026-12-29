import 'package:equatable/equatable.dart';

/// What a centre's price is for (issue #5286). Stored by name; a name this
/// build does not know reads as [custom].
enum PriceKind {
  singleDive,
  divePackage,
  gearRental,
  nitrox,
  boatFee,
  parkFee,
  course,
  custom;

  /// Whether a price of this kind is always charged per [defaultUnit]: a
  /// single dive is per dive and a package is the whole package, because
  /// the per-dive price and the trip estimate read their amounts that way.
  bool get fixesUnit =>
      this == PriceKind.singleDive || this == PriceKind.divePackage;

  /// The unit a new price of this kind starts with.
  PriceUnit get defaultUnit => switch (this) {
    PriceKind.singleDive => PriceUnit.perDive,
    PriceKind.gearRental => PriceUnit.perDay,
    PriceKind.nitrox => PriceUnit.perFill,
    PriceKind.divePackage ||
    PriceKind.boatFee ||
    PriceKind.parkFee ||
    PriceKind.course ||
    PriceKind.custom => PriceUnit.each,
  };
}

/// What a price is charged per. A package's price is for the whole
/// package, so it is [each].
enum PriceUnit { perDive, perDay, perFill, each }

/// One price on a dive centre's list (issue #5286): reference data for
/// comparing centres and estimating a trip. What was paid is recorded on
/// trips and dives, never here.
class DiveCenterPrice extends Equatable {
  final String id;
  final String diveCenterId;
  final PriceKind kind;

  /// The diver's own name for the price; null shows the kind's name.
  final String? label;

  /// How many dives a [PriceKind.divePackage] covers.
  final int? diveCount;
  final PriceUnit unit;

  /// The price, in [currency]. A package's amount is the whole package.
  final double amount;

  /// ISO 4217 code; null means the diver's default currency.
  final String? currency;
  final String notes;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;

  const DiveCenterPrice({
    required this.id,
    required this.diveCenterId,
    required this.kind,
    this.label,
    this.diveCount,
    required this.unit,
    required this.amount,
    this.currency,
    this.notes = '',
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  /// How many dives the price buys: 1 for a single dive, the package's
  /// count for a package, null for anything that is not dives.
  int? get divesCovered => switch (kind) {
    PriceKind.singleDive => 1,
    PriceKind.divePackage => (diveCount ?? 0) > 0 ? diveCount : null,
    _ => null,
  };

  /// The price of one dive, for a single dive or a package.
  double? get perDiveAmount {
    final dives = divesCovered;
    return dives == null ? null : amount / dives;
  }

  /// A stored kind name, tolerating a value this build does not know.
  static PriceKind kindFromName(String? name) => PriceKind.values.firstWhere(
    (k) => k.name == name,
    orElse: () => PriceKind.custom,
  );

  /// A stored unit name, tolerating a value this build does not know.
  static PriceUnit unitFromName(String? name) => PriceUnit.values.firstWhere(
    (u) => u.name == name,
    orElse: () => PriceUnit.each,
  );

  DiveCenterPrice copyWith({
    String? id,
    String? diveCenterId,
    PriceKind? kind,
    Object? label = _undefined,
    Object? diveCount = _undefined,
    PriceUnit? unit,
    double? amount,
    Object? currency = _undefined,
    String? notes,
    int? sortOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => DiveCenterPrice(
    id: id ?? this.id,
    diveCenterId: diveCenterId ?? this.diveCenterId,
    kind: kind ?? this.kind,
    label: label == _undefined ? this.label : label as String?,
    diveCount: diveCount == _undefined ? this.diveCount : diveCount as int?,
    unit: unit ?? this.unit,
    amount: amount ?? this.amount,
    currency: currency == _undefined ? this.currency : currency as String?,
    notes: notes ?? this.notes,
    sortOrder: sortOrder ?? this.sortOrder,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [
    id,
    diveCenterId,
    kind,
    label,
    diveCount,
    unit,
    amount,
    currency,
    notes,
    sortOrder,
    createdAt,
    updatedAt,
  ];
}

const Object _undefined = Object();
