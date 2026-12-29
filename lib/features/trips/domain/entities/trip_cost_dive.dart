import 'package:equatable/equatable.dart';

/// A logged dive as a trip's Costs list reads it (issue #5959): enough to
/// name it, to choose it for a cost line and to count its own cost.
class TripCostDive extends Equatable {
  final String id;
  final int? number;
  final DateTime dateTime;

  /// The trip the dive is on, which may be a side trip of the one shown.
  final String tripId;
  final String? siteName;
  final String? centerId;
  final String? centerName;

  /// The cost typed on the dive, in [currency]; null when it has none.
  final double? cost;

  /// ISO 4217 code; null means the diver's default currency.
  final String? currency;

  const TripCostDive({
    required this.id,
    required this.number,
    required this.dateTime,
    required this.tripId,
    this.siteName,
    this.centerId,
    this.centerName,
    this.cost,
    this.currency,
  });

  @override
  List<Object?> get props => [
    id,
    number,
    dateTime,
    tripId,
    siteName,
    centerId,
    centerName,
    cost,
    currency,
  ];
}
