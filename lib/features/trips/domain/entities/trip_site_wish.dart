import 'package:equatable/equatable.dart';

/// A dive site the diver wants to dive on a trip, before any dive there is
/// planned. Whether it has been planned or dived is not stored: it is read
/// from the trip's dives at the site ([tripSiteWishStatus]). [checkedOffAt]
/// is the diver's own tick, for a wish met some other way.
class TripSiteWish extends Equatable {
  final String id;
  final String tripId;
  final String siteId;
  final DateTime? checkedOffAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const TripSiteWish({
    required this.id,
    required this.tripId,
    required this.siteId,
    this.checkedOffAt,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isCheckedOff => checkedOffAt != null;

  TripSiteWish copyWith({
    String? id,
    String? tripId,
    String? siteId,
    DateTime? Function()? checkedOffAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => TripSiteWish(
    id: id ?? this.id,
    tripId: tripId ?? this.tripId,
    siteId: siteId ?? this.siteId,
    checkedOffAt: checkedOffAt != null ? checkedOffAt() : this.checkedOffAt,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [
    id,
    tripId,
    siteId,
    checkedOffAt,
    createdAt,
    updatedAt,
  ];
}
