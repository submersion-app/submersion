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
    required this.createdAt,
    required this.updatedAt,
  });

  /// What the line comes to: [quantity] times [unitAmount].
  double get total => quantity * unitAmount;

  bool get isPaid => status == TripCostStatus.paid;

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
    createdAt,
    updatedAt,
  ];
}

const Object _undefined = Object();
