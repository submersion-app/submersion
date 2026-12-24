import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';

/// Whether a trip cost line is an estimate or money spent (issue #5286).
/// Planned lines never count as spent.
enum TripCostStatus { planned, paid }

/// One cost line on a trip (issue #5286): a package, rental, fee or
/// anything else, planned or paid. It belongs to the diver profile that
/// entered it.
class TripCost extends Equatable {
  final String id;
  final String tripId;
  final String diverId;
  final String? diveCenterId;

  /// The centre price the line was made from. The line keeps its own
  /// amount whatever happens to that price later.
  final String? sourcePriceId;
  final PriceKind kind;
  final String description;
  final double quantity;
  final double unitAmount;

  /// ISO 4217 code; null means the diver's default currency.
  final String? currency;
  final TripCostStatus status;

  /// When a paid line was paid; null while planned.
  final DateTime? paidOn;
  final String notes;
  final int sortOrder;

  /// How many dives one of [quantity] covers, for a dive package; null while
  /// the diver has not said (issue #5959).
  final int? divesEach;

  /// The course a course line pays for.
  final String? courseId;

  /// The dives that used this line, oldest first: only those that count
  /// (`trip_cost_dive_sql.dart`).
  final List<String> diveIds;
  final DateTime createdAt;
  final DateTime updatedAt;

  const TripCost({
    required this.id,
    required this.tripId,
    required this.diverId,
    this.diveCenterId,
    this.sourcePriceId,
    required this.kind,
    this.description = '',
    this.quantity = 1,
    required this.unitAmount,
    this.currency,
    required this.status,
    this.paidOn,
    this.notes = '',
    this.sortOrder = 0,
    this.divesEach,
    this.courseId,
    this.diveIds = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  /// What the line comes to: [quantity] times [unitAmount].
  double get total => quantity * unitAmount;

  bool get isPaid => status == TripCostStatus.paid;

  /// How many whole dives the line covers: a package's count times its
  /// quantity, a single dive line's quantity, and none for any other kind.
  /// `tripCostDivesCoveredSql` is the same count in SQL.
  int get divesCovered {
    final each = switch (kind) {
      PriceKind.divePackage => divesEach ?? 0,
      PriceKind.singleDive => 1,
      _ => 0,
    };
    // The small addend keeps 2.3 of a 10-dive package at 23, not 22.
    return (quantity * each + 0.000001).floor();
  }

  /// How many covered dives are not used yet.
  int get divesLeft => math.max(0, divesCovered - diveIds.length);

  /// What one dive on the line costs, or null when it covers none. Past the
  /// count it is spread over every dive, so the shares never add up to more
  /// than the line's [total].
  double? get diveShare =>
      divesCovered < 1 ? null : total / math.max(divesCovered, diveIds.length);

  /// Whether the line sets the cost of its dives: only money actually spent
  /// does.
  bool get setsDiveCost => isPaid && divesCovered > 0;

  /// A stored status name, tolerating a value this build does not know as
  /// planned, so an unknown line never counts as spent.
  static TripCostStatus statusFromName(String? name) => TripCostStatus.values
      .firstWhere((s) => s.name == name, orElse: () => TripCostStatus.planned);

  TripCost copyWith({
    String? id,
    String? tripId,
    String? diverId,
    Object? diveCenterId = _undefined,
    Object? sourcePriceId = _undefined,
    PriceKind? kind,
    String? description,
    double? quantity,
    double? unitAmount,
    Object? currency = _undefined,
    TripCostStatus? status,
    Object? paidOn = _undefined,
    String? notes,
    int? sortOrder,
    Object? divesEach = _undefined,
    Object? courseId = _undefined,
    List<String>? diveIds,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => TripCost(
    id: id ?? this.id,
    tripId: tripId ?? this.tripId,
    diverId: diverId ?? this.diverId,
    diveCenterId: diveCenterId == _undefined
        ? this.diveCenterId
        : diveCenterId as String?,
    sourcePriceId: sourcePriceId == _undefined
        ? this.sourcePriceId
        : sourcePriceId as String?,
    kind: kind ?? this.kind,
    description: description ?? this.description,
    quantity: quantity ?? this.quantity,
    unitAmount: unitAmount ?? this.unitAmount,
    currency: currency == _undefined ? this.currency : currency as String?,
    status: status ?? this.status,
    paidOn: paidOn == _undefined ? this.paidOn : paidOn as DateTime?,
    notes: notes ?? this.notes,
    sortOrder: sortOrder ?? this.sortOrder,
    divesEach: divesEach == _undefined ? this.divesEach : divesEach as int?,
    courseId: courseId == _undefined ? this.courseId : courseId as String?,
    diveIds: diveIds ?? this.diveIds,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [
    id,
    tripId,
    diverId,
    diveCenterId,
    sourcePriceId,
    kind,
    description,
    quantity,
    unitAmount,
    currency,
    status,
    paidOn,
    notes,
    sortOrder,
    divesEach,
    courseId,
    diveIds,
    createdAt,
    updatedAt,
  ];
}

const Object _undefined = Object();
